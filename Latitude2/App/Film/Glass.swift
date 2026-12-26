import LatitudeKit
import Metal
import simd
import SwiftUI

/// How the film's three panes of glass move: shadows, midtones and highlights, in a metal holder round the live picture. Changing the film
/// opens the holder in depth and slides the new film's panes in one after another; a photograph opens it a little and lets the light run through.
struct GlassMotion: Equatable {
    /// Where it stands along the films, 0 the first, and how fast it goes, in films a second.
    private(set) var at = 0.0, speed = 0.0
    /// 0 closed and flat on the picture, 1 open.
    private(set) var open = 0.0
    private var opening = 0.0, slides = false
    /// Seconds since the shutter; nil when no photograph is being taken.
    private(set) var shot: Double?
    static let shotTime = 0.34

    init(at: Double = 0) { self.at = at }
    var isStill: Bool { open == 0 && shot == nil && !slides && speed == 0 }
    mutating func shoot() { shot = 0 }

    /// Follows the finger while it is `held`, and is drawn to `target` on a spring once it is let go.
    mutating func step(_ seconds: Double, to target: Double, held: Bool) {
        let dt = min(max(seconds, 0.001), 0.034)
        if held {
            if abs(target - at) > 0.004 { slides = true }
            speed = 0.6 * speed + 0.4 * (target - at) / dt; at = target
        } else {
            for _ in 0..<2 { speed += ((target - at) * 210 - speed * 25) * dt / 2; at += speed * dt / 2 }
            slides = abs(target - at) > 0.02 || abs(speed) > 0.5
            if abs(target - at) < 0.001, abs(speed) < 0.02 { at = target; speed = 0 }
        }
        for _ in 0..<2 { opening += (((slides ? 1 : 0) - open) * 130 - opening * 22.8) * dt / 2; open = min(max(open + opening * dt / 2, 0), 1) }
        if open < 0.002, !slides { open = 0; opening = 0 }
        if let s = shot { shot = s + dt >= Self.shotTime ? nil : s + dt }
    }

    /// The film on the left, and how far the next one is in, 0 to 1.
    func films(of count: Int) -> (first: Int, in: Double) {
        let p = min(max(at, 0), Double(count - 1)), i = min(Int(p), count - 1), f = p - Double(i)
        return f > 0.9995 ? (min(i + 1, count - 1), 0) : f < 0.0005 ? (i, 0) : (i, f)
    }
    static func ease(_ x: Double) -> Double { let t = min(max(x, 0), 1); return t * t * (3 - 2 * t) }
    /// How far in a pane is at that share of the change: the highlights (2) first, the shadows (0) last.
    static func slid(_ share: Double, pane: Int) -> Double { ease(share * 1.75 - Double(2 - pane) * 0.375) }
    /// Open for the change, or a third for a photograph.
    var parted: Double { max(open, shot.map { sin($0 / Self.shotTime * .pi) * 0.34 } ?? 0) }
}

/// Where the glass stands in front of the eye: for each pane and the holder, from a point on the screen back to the point on it.
struct GlassPose {
    /// Points on the panes count from the picture's middle, on the screen from the stage's.
    let back: [simd_float3x3]

    init(picture: CGRect, stage: CGRect, parted a: Double, sway: Double) {
        let eye = 3 * max(picture.width, picture.height)
        // Tilted back a little and turned about its upright, as the finger pushes it.
        let x = 0.09 * a, y = (0.36 - min(max(sway * 0.022, -0.1), 0.1)) * a, z = 0.012 * a
        let rx = simd_double3x3(rows: [.init(1, 0, 0), .init(0, cos(x), -sin(x)), .init(0, sin(x), cos(x))])
        let ry = simd_double3x3(rows: [.init(cos(y), 0, -sin(y)), .init(0, 1, 0), .init(sin(y), 0, cos(y))])
        let rz = simd_double3x3(rows: [.init(cos(z), -sin(z), 0), .init(sin(z), cos(z), 0), .init(0, 0, 1)])
        let r = rx * ry * rz, middle = SIMD3(picture.midX - stage.midX, picture.midY - stage.midY, -340 * a)
        back = [-105, 0, 105, 108].map { depth in
            let t = middle + r.columns.2 * depth * a
            func seen(_ v: SIMD3<Double>, _ w: Double) -> SIMD3<Double> { .init(eye * v.x, eye * v.y, w * eye - v.z) }
            let m = simd_double3x3(columns: (seen(r.columns.0, 0), seen(r.columns.1, 0), seen(t, 1))).inverse
            func f(_ c: SIMD3<Double>) -> SIMD3<Float> { SIMD3<Float>(c / m.columns.2.z) }
            return simd_float3x3(columns: (f(m.columns.0), f(m.columns.1), f(m.columns.2)))
        }
    }
}

/// The glass over the live picture; nothing at all while it stands still, or under Reduce Motion, where the picture simply changes.
struct GlassStage: View {
    let deck: FilmDeck, layout: FilmLayout, renderer: ViewfinderRenderer, hdr: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let on = !reduceMotion && deck.wind == 0 && deck.lift == 0 && !deck.rolls, area = layout.base
        GlassSurface(deck: deck, renderer: renderer, hdr: hdr, picture: layout.picture.offsetBy(dx: -area.minX, dy: -area.minY), edge: layout.print.height, margin: layout.print.minX - area.minX,
                     isOn: on, at: deck.at, isHeld: deck.held == .film, isOpen: deck.open == .film, says: deck.open == .film || deck.asks != nil, shots: deck.films ? 0 : deck.controls.shots)
            .place(area)
            .allowsHitTesting(false).accessibilityHidden(true)
    }
}
/// What starts it moving is given to it by value, so that each change of it comes through.
private struct GlassSurface: UIViewRepresentable {
    let deck: FilmDeck, renderer: ViewfinderRenderer, hdr: Bool, picture: CGRect, edge: CGFloat, margin: CGFloat, isOn: Bool, at: Double, isHeld: Bool, isOpen: Bool, says: Bool, shots: Int
    func makeUIView(context: Context) -> GlassView { GlassView(deck: deck, renderer: renderer, shots: shots) }
    func updateUIView(_ v: GlassView, context: Context) {
        v.picture = picture; v.edge = edge; v.margin = margin; v.says = says; v.hdr = hdr
        v.follow(isOn: isOn, at: at, isHeld: isHeld, isOpen: isOpen, shots: shots)
    }
    static func dismantleUIView(_ v: GlassView, coordinator: ()) { v.rest() }
}

/// The surface it is drawn on, at the display's own pace: the camera's frames come more slowly, and the finger does not wait for them.
final class GlassView: UIView {
    override class var layerClass: AnyClass { CAMetalLayer.self }
    var picture = CGRect.zero, edge: CGFloat = 28, margin: CGFloat = 0, says = false, hdr = false
    private let deck: FilmDeck, renderer: ViewfinderRenderer
    private var motion = GlassMotion(), link: CADisplayLink?, last: CFTimeInterval?, waited = 0.0
    private var wasOpen = false, shots: Int, landed = 0
    private var names: [String: (texture: MTLTexture, name: CGFloat)] = [:], namesWidth: CGFloat = 0

    init(deck: FilmDeck, renderer: ViewfinderRenderer, shots: Int) {
        self.deck = deck; self.renderer = renderer; self.shots = shots
        super.init(frame: .zero)
        isOpaque = false; layer.isHidden = true
        guard let gpu = CanisterLayer.gpu, let metal = layer as? CAMetalLayer else { return }
        metal.device = gpu.device; metal.isOpaque = false
    }
    required init?(coder: NSCoder) { nil }

    func follow(isOn: Bool, at: Double, isHeld: Bool, isOpen: Bool, shots now: Int) {
        defer { wasOpen = isOpen; shots = now }
        guard isOn, window != nil, Self.pipes != nil else { rest(); motion = GlassMotion(at: at); return }
        let isMoving = link != nil
        // The films have just been opened, or another was loaded elsewhere: it is there at once.
        if !isMoving, !isOpen && !wasOpen || isOpen && !wasOpen { motion = GlassMotion(at: at) }
        if now > shots { motion.shoot() }
        if !isMoving, isHeld || motion.shot != nil || abs(at - motion.at) > 0.002 { start() }
    }

    private func start() {
        last = nil; waited = 0; landed = 0
        ask()                                            // the next camera frame already comes in both films
        let made = CADisplayLink(target: self, selector: #selector(draw(at:)))
        made.preferredFrameRateRange = .init(minimum: 60, maximum: 120, preferred: 120)
        made.add(to: .main, forMode: .common)
        link = made
    }
    func rest() {
        guard link != nil else { return }
        link?.invalidate(); link = nil
        renderer.glassFilms = []
        layer.isHidden = true
    }
    override func didMoveToWindow() { super.didMoveToWindow(); if window == nil { rest() } else { contentScaleFactor = window!.screen.scale } }

    private var films: (a: FilmStock, b: FilmStock?, in: Double) {
        let all = deck.stocks, (i, f) = motion.films(of: all.count)
        return (all[i], f > 0 ? all[i + 1] : nil, f)
    }
    private func ask() { let f = films, wanted = [f.a] + (f.b.map { [$0] } ?? []); if renderer.glassFilms != wanted { renderer.glassFilms = wanted } }

    @objc private func draw(at link: CADisplayLink) {
        let now = link.targetTimestamp, dt = last.map { now - $0 } ?? 1 / 120
        last = now
        let held = deck.held == .film
        // Nothing moves before the first frame to show; a camera that sends none for a while is not waited for.
        if renderer.glassFrame == nil {
            waited += dt
            if waited > 0.3, !held { motion = GlassMotion(at: deck.at); rest() }
            if !held || abs(deck.at - motion.at) < 0.004 { return }
        }
        motion.step(dt, to: deck.at, held: held)
        if motion.isStill, !held { return rest() }
        ask()
        feelThePanes()
        paint()
    }

    /// Each pane that comes home clicks; the first is the film's own detent, and in a quick run through the films only that one plays.
    private func feelThePanes() {
        let f = films.in, home = (0..<2).filter { GlassMotion.slid(f, pane: $0) >= 0.98 }.count
        if home != landed, motion.open > 0.3, abs(motion.speed) < 4, f > 0.5 { deck.feel(.tick) }
        landed = home
    }

    private func paint() {
        guard let pipes = Self.pipes, let gpu = CanisterLayer.gpu, let metal = layer as? CAMetalLayer, let frame = renderer.glassFrame, bounds.width > 0, bounds.height > 0 else { return }
        ScreenRange.apply(to: metal, hdr: hdr, sdrFormat: .bgra8Unorm)
        let size = CGSize(width: bounds.width * contentScaleFactor, height: bounds.height * contentScaleFactor)
        if metal.drawableSize != size { metal.drawableSize = size }
        let f = films
        // A film passed quicker than the camera's frames is not in the last one: the nearest that is stands in for it.
        func texture(_ s: FilmStock) -> MTLTexture? { frame.films.firstIndex(of: s.id).map { frame.textures[$0] } }
        guard let a = texture(f.a) ?? frame.textures.first, let b = f.b.map({ texture($0) ?? a }) ?? .some(a),
              let nameA = name(f.a), let nameB = name(f.b ?? f.a), let drawable = metal.nextDrawable(), let commands = gpu.queue.makeCommandBuffer() else { return }
        Self.encode(motion, picture: picture, stage: bounds, edge: edge, margin: margin, says: says, scale: contentScaleFactor, films: [a, b], count: deck.stocks.count, names: [nameA, nameB], isLinear: frame.isLinear,
                    with: metal.pixelFormat == .rgba16Float ? pipes.wide : pipes.plain, into: drawable.texture, on: commands)
        commands.present(drawable); commands.commit()
        if layer.isHidden { CATransaction.begin(); CATransaction.setDisableActions(true); layer.isHidden = false; CATransaction.commit() }
    }

    /// The glass as it stands, in one pass over everything in `target`.
    static func encode(_ motion: GlassMotion, picture: CGRect, stage: CGRect, edge: CGFloat, margin: CGFloat = 0, says: Bool = false, scale: CGFloat, films: [MTLTexture], count: Int = FilmStock.all.count, names: [(texture: MTLTexture, name: CGFloat)],
                       isLinear: Bool, with pipe: MTLRenderPipelineState, into target: MTLTexture, on commands: MTLCommandBuffer) {
        let f = motion.films(of: count), parted = motion.parted, pose = GlassPose(picture: picture, stage: stage, parted: parted, sway: motion.speed)
        var back = pose.back
        let shot = motion.shot.map { $0 / GlassMotion.shotTime }
        let slid = (0..<3).map { (pane: Int) -> Float in Float(GlassMotion.slid(f.in, pane: pane)) }
        // The light runs through the panes one behind the other, over a picture gone dark for a moment.
        let light = (0..<3).map { (k: Int) -> Float in
            guard let shot else { return -9 }
            return Float(shot * 2.4 - 0.5 - Double(2 - k) * 0.22)
        }
        let dim: Double = shot.map { (t: Double) -> Double in 1 - 0.62 * GlassMotion.ease(t / 0.08) * GlassMotion.ease((1 - t) / 0.3) } ?? 1
        func four(_ x: CGFloat, _ y: CGFloat, _ z: CGFloat, _ w: CGFloat) -> SIMD4<Float> { .init(Float(x), Float(y), Float(z), Float(w)) }
        var values: [SIMD4<Float>] = []
        values.append(four(stage.width / 2, stage.height / 2, scale, parted))
        values.append(four(picture.width, picture.height, stage.width, edge))
        values.append(.init(slid[0], slid[1], slid[2], Float(GlassMotion.ease(f.in))))
        values.append(.init(light[0], light[1], light[2], Float(dim)))
        values.append(four(names[0].name / stage.width, names[1].name / stage.width, says ? 1 : 0, isLinear ? 1 : 0))
        values.append(four(margin, 0, 0, 0))
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target; pass.colorAttachments[0].loadAction = .dontCare; pass.colorAttachments[0].storeAction = .store
        guard let e = commands.makeRenderCommandEncoder(descriptor: pass) else { return }
        e.setRenderPipelineState(pipe)
        e.setFragmentBytes(&back, length: MemoryLayout<simd_float3x3>.stride * back.count, index: 0)
        e.setFragmentBytes(&values, length: MemoryLayout<SIMD4<Float>>.stride * values.count, index: 1)
        for (i, t) in (films + names.map(\.texture)).enumerated() { e.setFragmentTexture(t, index: i) }
        e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        e.endEncoding()
    }

    /// The holder's edge with a film's name and what it is like, drawn once.
    private func name(_ s: FilmStock) -> (texture: MTLTexture, name: CGFloat)? {
        if namesWidth != bounds.width { names = [:]; namesWidth = bounds.width }
        if let made = names[s.id] { return made }
        let width = (s.name.uppercased() as NSString).size(withAttributes: [.font: UIFont(name: "DINAlternate-Bold", size: 13) ?? .boldSystemFont(ofSize: 13)]).width
        let drawn = ImageRenderer(content: HStack {
            Color.clear.frame(width: 6, height: 6)
            Text(s.name.uppercased()).lineLimit(1).fixedSize()
            Spacer(minLength: 14)
            Text(s.character).font(.system(size: 11)).opacity(0.72).lineLimit(1).minimumScaleFactor(0.6)
        }.font(Barrel.din(13)).foregroundStyle(.white).padding(.horizontal, 16 + margin).frame(width: bounds.width, height: edge))
        drawn.scale = contentScaleFactor
        guard let image = drawn.cgImage, let texture = CanisterLayer.gpu?.picture(image) else { return nil }
        names[s.id] = (texture, margin + 16 + 6 + 8 + width + 6)
        return names[s.id]
    }

    // MARK: The shader

    struct Pipes: @unchecked Sendable { let plain: MTLRenderPipelineState, wide: MTLRenderPipelineState }      // Metal's own objects, safe from any thread
    nonisolated static let pipes: Pipes? = {
        guard let device = CanisterLayer.gpu?.device else { return nil }
        do {
            let library = try device.makeLibrary(source: shader, options: nil)
            func made(_ format: MTLPixelFormat) throws -> MTLRenderPipelineState {
                let d = MTLRenderPipelineDescriptor()
                d.vertexFunction = library.makeFunction(name: "all"); d.fragmentFunction = library.makeFunction(name: "glass")
                d.colorAttachments[0].pixelFormat = format
                return try device.makeRenderPipelineState(descriptor: d)
            }
            return Pipes(plain: try made(.bgra8Unorm), wide: try made(.rgba16Float))
        } catch {
            assertionFailure("the glass shader does not compile: \(error)")
            return nil
        }
    }()
    nonisolated static func warm() { Task.detached(priority: .utility) { _ = pipes } }

    /// `v[0]`: the stage's middle, pixels in a point, how far it is parted. `v[1]`: the picture's size, the holder's width, its lower edge.
    /// `v[2]`: how far each new pane is in, and the new name. `v[3]`: where the light is on each pane, and how bright the picture.
    /// `v[4]`: where each name ends along the edge, whether what the film is like is said, whether the pictures are linear light. `v[5].x`: what the holder is wider than its writing.
    /// All of it is worked out in linear light. The picture comes out with its alpha multiplied in.
    nonisolated private static let shader = """
    #include <metal_stdlib>
    using namespace metal;
    vertex float4 all(uint i [[vertex_id]]) { return float4(i == 1 ? 3 : -1, i == 2 ? 3 : -1, 0, 1); }
    static float3 toLinear(float3 c) { return select(pow((c + 0.055) / 1.055, 2.4), c / 12.92, c <= 0.04045); }
    static float3 toScreen(float3 c) { return select(1.055 * pow(max(c, 1e-6), 1 / 2.4) - 0.055, c * 12.92, c <= 0.0031308); }
    static float hash(float2 p) { return fract(sin(dot(p, float2(127.1, 311.7))) * 43758.5453); }
    static float box(float2 p, float2 half_, float r) { const float2 d = abs(p) - half_ + r; return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0) - r; }

    fragment float4 glass(float4 pixel [[position]], constant float3x3 *back [[buffer(0)]], constant float4 *v [[buffer(1)]],
                          texture2d<float> first [[texture(0)]], texture2d<float> second [[texture(1)]],
                          texture2d<float> nameA [[texture(2)]], texture2d<float> nameB [[texture(3)]]) {
        constexpr sampler s(filter::linear, address::clamp_to_edge);
        const float2 at = pixel.xy / v[0].z - v[0].xy, size = v[1].xy;
        const float a = v[0].w, shown = smoothstep(0.0, 0.15, a);
        const bool linear = v[4].w > 0.5;
        const float margin = v[5].x;
        float2 on[4]; float fine[4];
        for (int k = 0; k < 4; k++) { const float3 q = back[k] * float3(at, 1); on[k] = q.xy / q.z; fine[k] = max(length(fwidth(on[k])) * 0.7, 1e-3); }

        float3 light = 0; float cover = smoothstep(0.0, 0.1, a);
        for (int k = 0; k < 3; k++) {
            const float2 g = on[k]; const float w = fine[k];
            const float past = abs(g.x) - size.x / 2;
            for (int j = 0; j < (v[2].w > 0 ? 2 : 1); j++) {
                const float2 l = g - float2((j - v[2][k]) * (size.x + 7 * a), 0), e = size / 2 - abs(l);
                const float edge = min(e.x, e.y), inside = saturate(edge / w + 0.5);
                if (inside <= 0) continue;
                const float window = saturate(0.5 - past / w) * inside;
                const float2 u = g / size + 0.5;
                float3 q = j == 0 ? first.sample(s, u, level(0)).rgb : second.sample(s, u, level(0)).rgb;
                if (!linear) q = toLinear(q);
                // Its share of the picture: the dark, the middle or the bright.
                const float tone = sqrt(saturate(dot(q, float3(0.3, 0.6, 0.1))));
                const float high = smoothstep(0.40, 0.84, tone), low = min(1 - smoothstep(0.10, 0.52, tone), 1 - high);
                const float share = k == 0 ? low : k == 1 ? 1 - high - low : high;
                light += q * share * v[3].w * window;
                // The glass itself: a bright cut edge, a streak of light on its face.
                const float slant = l.x / size.x - l.y / size.y * 0.32;
                const float streak = smoothstep(0.13, 0.0, abs(slant + 0.22)) + 0.4 * smoothstep(0.03, 0.0, abs(slant + 0.03));
                light += shown * inside * (1 - smoothstep(0.0, 110.0, past)) * (0.46 * smoothstep(1.9, 0.5, edge) + 0.05 * smoothstep(9.0, 2.0, edge) + 0.030 * streak + 0.006);
                const float run = (u.x + (1 - u.y) * 0.3 - v[3][k]) * 9;
                light += window * float3(1, 0.985, 0.97) * exp(-run * run) * 0.10;
                cover = max(cover, window);
            }
        }

        // The holder: black metal round the picture, wider at its sides once it stands free of the film.
        const float2 p = on[3]; const float w = fine[3], side = mix((v[1].z - size.x) / 2, max((v[1].z - size.x) / 2, 13.0), shown), top = mix(6.0, 13.0, shown);
        const float2 centre = float2(0, (v[1].w - top) / 2), half_ = float2(size.x / 2 + side, (size.y + v[1].w + top) / 2);
        const float out = box(p - centre, half_, 14 * shown), hole = box(p, size / 2, 5 * shown);
        const float metal = saturate(0.5 - out / w) * saturate(0.5 + hole / w);
        const float grain = hash(floor(p * 1.7)) * 0.5 + hash(floor(p * 0.8) + 9) * 0.5;
        float3 c = mix(float3(0.0109), float3(0.017, 0.017, 0.018) * (0.55 + 0.5 * (0.5 - p.y / size.y)) * (0.86 + grain * 0.28), shown);
        c += shown * (smoothstep(3.2, 0.0, hole) * 0.05 + smoothstep(-2.0, 0.0, out) * 0.13);
        const float y = (p.y - size.y / 2) / v[1].w, x = p.x / v[1].z + 0.5;
        if (y > 0 && y < 1) {
            const float f = v[2].w;
            float ink = 0;
            if (x + f < 1) ink += nameA.sample(s, float2(x + f, y), level(0)).a * (1 - smoothstep(0.0, 0.45, f)) * (x + f < v[4].x ? 1 : v[4].z);
            if (f > 0 && x + f > 1) ink += nameB.sample(s, float2(x + f - 1, y), level(0)).a * smoothstep(0.55, 1.0, f) * (x + f - 1 < v[4].y ? 1 : v[4].z);
            ink *= smoothstep(24.0, 28.0, x * v[1].z - margin);        // it leaves behind the red point
            c = mix(c, float3(0.90, 0.90, 0.89), saturate(ink));
            c = mix(c, float3(0.871, 0.032, 0.025), smoothstep(3.5, 2.7, length(float2(x * v[1].z - margin - 19, (y - 0.5) * v[1].w))));
        }
        light = mix(light, c, metal); cover = max(cover, metal);
        return float4((linear ? light : toScreen(saturate(light))) * cover, cover);
    }
    """
}
