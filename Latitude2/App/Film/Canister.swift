import Metal
import QuartzCore
import SwiftUI

/// A picture just taken, on its way from the gate into the canister, which is the gallery's key.
struct Flight: Identifiable {
    var id = UUID()
    let image: CGImage
    /// What the key showed when it left: it shows that until this one has landed.
    let before: CGImage?
    var isClip = false
    /// How long it stays unseen: the glass is still over the picture it leaves from.
    var wait = 0.0
}

/// How the film runs in. Its near edge is drawn to the mouth first, the film narrowing as it goes; the rest follows as a chain slides off a
/// table: x″ = λ²x, so cosh, from rest and ever faster, and it lands with its speed.
struct Canister: Equatable {
    static let grip = 0.26, time = 0.66

    /// The far edge, the length of the film, where it starts to narrow, the mouth, and the near edge, all along the way it runs.
    var far: CGFloat, length: CGFloat, narrows: CGFloat, mouth: CGFloat, near: CGFloat
    var bend: CGFloat

    /// The share of the way after the share `x` of the time.
    static func slid(_ x: Double, _ rate: Double) -> Double { (cosh(rate * min(max(x, 0), 1)) - 1) / (cosh(rate) - 1) }

    /// `from`: the picture's far and near edge; `mouth`: the middle of the key; all growing towards the key.
    init(at t: Double, from: ClosedRange<CGFloat>, mouth: CGFloat) {
        func far(_ t: Double) -> CGFloat { from.lowerBound + (mouth - from.lowerBound) * Self.slid(t / Self.time, 3) }
        func near(_ t: Double) -> CGFloat { from.upperBound + (mouth - from.upperBound) * Self.slid(t / Self.grip, 2.5) }
        self.far = far(t); self.near = near(t); self.mouth = mouth
        // Drawn out until the near edge is in the mouth; from there on it keeps its length and slides through.
        length = near(t) - far(min(max(t, 0), Self.grip))
        narrows = from.upperBound - (from.upperBound - from.lowerBound) * 0.45
        let x = min(max(t / Self.grip, 0), 1)
        bend = x * x * (3 - 2 * x)
    }
}

/// Draws one picture running in, and says when it has landed.
struct FlightView: View {
    let flight: Flight, picture: CGRect, key: CGPoint, sideways: Bool
    /// Half the mouth's width.
    var half: CGFloat = 17
    let landed: () -> Void

    var body: some View {
        // Only as much of the screen as it crosses.
        let area = picture.union(CGRect(x: key.x - 24, y: key.y - 24, width: 48, height: 48)).insetBy(dx: -24, dy: 0)
        FlightSurface(image: flight.image, wait: flight.wait, picture: picture.offsetBy(dx: -area.minX, dy: -area.minY), key: CGPoint(x: key.x - area.minX, y: key.y - area.minY), sideways: sideways, half: half)
            .place(area)
            .allowsHitTesting(false).accessibilityHidden(true)
            .task {
                guard CanisterLayer.held == nil else { return }
                try? await Task.sleep(for: .seconds(flight.wait + Canister.time + 0.02))
                landed()                     // also when the view goes away half way
            }
    }
}
private struct FlightSurface: UIViewRepresentable {
    let image: CGImage, wait: Double, picture: CGRect, key: CGPoint, sideways: Bool, half: CGFloat
    func makeUIView(context: Context) -> CanisterLayer { CanisterLayer(image, wait: wait) }
    func updateUIView(_ v: CanisterLayer, context: Context) { v.picture = picture; v.key = key; v.sideways = sideways; v.half = half }
}

/// The surface it is drawn on, at the display's own pace.
final class CanisterLayer: UIView {
    override class var layerClass: AnyClass { CAMetalLayer.self }
    var picture = CGRect.zero, key = CGPoint.zero, sideways = false, half: CGFloat = 17
    private let texture: MTLTexture?, wait: Double
    private var link: CADisplayLink?, start: CFTimeInterval?

    /// LAT2_FLIGHT=0.3 (debug builds) holds it at that moment, for screenshots.
    static let held: Double? = {
        #if DEBUG
        ProcessInfo.processInfo.environment["LAT2_FLIGHT"].flatMap(Double.init)
        #else
        nil
        #endif
    }()

    init(_ image: CGImage, wait: Double = 0) {
        self.wait = wait
        texture = Self.gpu?.picture(image)
        super.init(frame: .zero)
        isOpaque = false
        guard let gpu = Self.gpu, let metal = layer as? CAMetalLayer else { return }
        metal.device = gpu.device; metal.pixelFormat = .bgra8Unorm; metal.isOpaque = false
        metal.colorspace = CGColorSpace(name: CGColorSpace.displayP3)
    }
    required init?(coder: NSCoder) { nil }
    override func didMoveToWindow() {
        super.didMoveToWindow()
        link?.invalidate(); link = nil
        guard let window else { return }
        contentScaleFactor = window.screen.scale
        let made = CADisplayLink(target: self, selector: #selector(draw(at:)))
        made.preferredFrameRateRange = .init(minimum: 60, maximum: 120, preferred: 120)
        made.add(to: .main, forMode: .common)
        link = made
    }

    @objc private func draw(at link: CADisplayLink) {
        // From the first time it is asked for, so a busy moment at the shutter does not eat into the motion.
        if start == nil { start = link.targetTimestamp + wait }
        guard Self.held != nil || link.targetTimestamp >= start! else { return }
        guard let gpu = Self.gpu, let texture, let metal = layer as? CAMetalLayer, bounds.width > 0, bounds.height > 0 else { return }
        let size = CGSize(width: bounds.width * contentScaleFactor, height: bounds.height * contentScaleFactor)
        if metal.drawableSize != size { metal.drawableSize = size }
        guard let drawable = metal.nextDrawable(), let commands = gpu.queue.makeCommandBuffer() else { return }
        let sign: CGFloat = sideways && key.x < picture.midX ? -1 : 1
        let from = sideways ? (sign > 0 ? picture.minX...picture.maxX : -picture.maxX ... -picture.minX) : picture.minY...picture.maxY
        let c = Canister(at: Self.held ?? link.targetTimestamp - start!, from: from, mouth: sign * (sideways ? key.x : key.y))
        var values: [SIMD4<Float>] = [
            .init(Float(c.far), Float(c.length), Float(c.narrows), Float(c.mouth)),
            .init(Float(sideways ? picture.midY : picture.midX), Float((sideways ? picture.height : picture.width) / 2), Float(sideways ? key.y : key.x), Float(half)),
            .init(sideways ? 1 : 0, Float(sign), Float(c.bend), Float(c.near)), .init(Float(contentScaleFactor), 0, 0, 0),
        ]
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawable.texture; pass.colorAttachments[0].loadAction = .clear; pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
        guard let e = commands.makeRenderCommandEncoder(descriptor: pass) else { return }
        e.setRenderPipelineState(gpu.pipeline)
        e.setFragmentBytes(&values, length: MemoryLayout<SIMD4<Float>>.stride * values.count, index: 0)
        e.setFragmentTexture(texture, index: 0)
        e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        e.endEncoding()
        commands.present(drawable); commands.commit()
    }

    /// Compiled once; `warm` does it before the first shot needs it.
    struct Pipe: @unchecked Sendable {      // Metal's own objects, safe from any thread
        let device: MTLDevice, queue: MTLCommandQueue, pipeline: MTLRenderPipelineState
        func picture(_ image: CGImage) -> MTLTexture? {
            let w = image.width, h = image.height
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
            guard let texture = device.makeTexture(descriptor: d), let space = CGColorSpace(name: CGColorSpace.displayP3),
                  let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space,
                                    bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
            c.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            guard let bytes = c.data else { return nil }
            texture.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: bytes, bytesPerRow: w * 4)
            return texture
        }
    }
    nonisolated static let gpu: Pipe? = {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(), let library = try? device.makeLibrary(source: shader, options: nil) else { return nil }
        let d = MTLRenderPipelineDescriptor()
        d.vertexFunction = library.makeFunction(name: "all"); d.fragmentFunction = library.makeFunction(name: "canister")
        d.colorAttachments[0].pixelFormat = .bgra8Unorm
        return (try? device.makeRenderPipelineState(descriptor: d)).map { Pipe(device: device, queue: queue, pipeline: $0) }
    }()
    nonisolated static func warm() { Task.detached(priority: .utility) { _ = gpu } }

    /// `v[0]`: the film's far edge, its length, where it starts to narrow, the mouth. `v[1]`: the picture's middle and half width, the
    /// mouth's middle and half width. `v[2]`: the axis it runs along (0 down, 1 sideways), its sign, how far it has bent, its near edge.
    /// `v[3].x`: pixels in a point. The picture comes out with its alpha multiplied in.
    nonisolated private static let shader = """
    #include <metal_stdlib>
    using namespace metal;
    vertex float4 all(uint i [[vertex_id]]) { return float4(i == 1 ? 3 : -1, i == 2 ? 3 : -1, 0, 1); }
    fragment float4 canister(float4 pixel [[position]], constant float4 *v [[buffer(0)]], texture2d<float> image [[texture(0)]]) {
        const float px = v[3].x;
        const float2 at = pixel.xy / px;
        const bool sideways = v[2].x > 0.5;
        const float a = v[2].y * (sideways ? at.x : at.y), c = sideways ? at.y : at.x;
        const float bend = v[2].z * smoothstep(0.0, 1.0, saturate((a - v[0].z) / max(v[0].w - v[0].z, 1.0)));
        const float middle = mix(v[1].x, v[1].z, bend), wide = mix(v[1].y, v[1].w, bend), out = abs(c - middle) - wide;
        const float past = max(v[0].x - a, a - min(v[2].w, v[0].w));
        const float ends = saturate(0.5 - past * px), cover = saturate(0.5 - out * px) * ends;
        const float shadow = 0.45 * v[2].z * exp(-max(out, 0.0) / 7.0) * ends;     // at its sides, once it has left the film
        if (cover <= 0) return float4(0, 0, 0, shadow);

        constexpr sampler s(filter::linear, address::clamp_to_edge);
        const float along = (a - v[0].x) / v[0].y, one = 1 / (2 * wide), across = 0.5 + (c - middle) * one, l = v[2].y > 0 ? along : 1 - along;
        float3 sum = 0;
        for (int i = 0; i < 4; i++) {        // narrowed, many of the picture's pixels fall on one of the screen's
            const float w = across + (i - 1.5) * one / (4 * px);
            sum += image.sample(s, sideways ? float2(l, w) : float2(w, l)).rgb;
        }
        // The light slides over the bend, and the film darkens towards the mouth.
        const float gleam = 0.16 * v[2].z * exp(-pow((bend - 0.3) / 0.14, 2.0));
        const float rim = 0.4 * v[2].z * saturate(1 + (out + 0.4) / 1.2);      // its cut edge catches the light, or it is lost on the black
        const float3 lit = sum / 4 * (1 - 0.5 * bend) + gleam + rim;
        return float4(saturate(lit) * cover, cover + shadow * (1 - cover));
    }
    """
}

/// Round the gallery's key: a red thread that runs for as long as a picture is on its way into Photos, and closes to a white ring, which lets
/// go, once one is there.
struct SaveThread: View {
    let saving: Bool, kept: Int
    /// A picture is still running in: the ring waits for it.
    let isFlying: () -> Bool
    @State private var closed = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private struct Ring { var part = 0.0, scale = 1.0, light = 0.0 }
    private static let side: CGFloat = 49, corner: CGFloat = 12.5
    private static let round = 4 * (side - 2 * corner) + 2 * .pi * corner

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Self.corner)
        ZStack {
            if saving {
                TimelineView(.animation(paused: reduceMotion)) { time in
                    shape.stroke(Film.red, style: .init(lineWidth: 2, lineCap: .round, dash: [Self.round * 0.3, Self.round * 0.7],
                                                        dashPhase: -Self.round * (time.date.timeIntervalSinceReferenceDate / 1.1).truncatingRemainder(dividingBy: 1)))
                }
                .transition(.opacity)
            }
            Color.clear.keyframeAnimator(initialValue: Ring(), trigger: closed) { [reduceMotion] _, r in
                shape.trim(from: 0, to: r.part).stroke(.white, style: .init(lineWidth: 2, lineCap: .round)).scaleEffect(reduceMotion ? 1 : r.scale).opacity(r.light)
            } keyframes: { _ in
                KeyframeTrack(\.part) { MoveKeyframe(0.3); SpringKeyframe(1, duration: 0.42, spring: .init(response: 0.36, dampingRatio: 1)) }
                KeyframeTrack(\.scale) { LinearKeyframe(1, duration: 0.42); SpringKeyframe(1.3, duration: 0.5, spring: .init(response: 0.5, dampingRatio: 1)) }
                KeyframeTrack(\.light) { MoveKeyframe(1); LinearKeyframe(1, duration: 0.42); CubicKeyframe(0, duration: 0.45) }
            }
        }
        .frame(width: Self.side, height: Self.side)
        .animation(.easeOut(duration: 0.2), value: saving)
        .allowsHitTesting(false).accessibilityHidden(true)
        .task(id: kept) {
            guard kept != closed else { return }
            while isFlying(), !Task.isCancelled { try? await Task.sleep(for: .milliseconds(40)) }
            if !Task.isCancelled { closed = kept }
        }
    }
}

/// The key takes the film's momentum: pushed along the way it came, and back on its spring.
struct Catch: ViewModifier {
    let landings: Int, way: CGVector
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func body(content: Content) -> some View {
        content.keyframeAnimator(initialValue: 0.0, trigger: landings) { [reduceMotion, way] view, push in
            view.scaleEffect(1 - (reduceMotion ? 0 : push * 0.016)).offset(x: reduceMotion ? 0 : way.dx * push, y: reduceMotion ? 0 : way.dy * push)
        } keyframes: { _ in
            CubicKeyframe(6, duration: 0.07)
            SpringKeyframe(0, duration: 0.6, spring: .init(mass: 1, stiffness: 320, damping: 15))
        }
    }
}
