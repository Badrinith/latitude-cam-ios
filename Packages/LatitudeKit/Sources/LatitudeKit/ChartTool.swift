// The Mac side of the colour chart: finding the chart, the overlay picture, the profile entry and its JSON.
// Mac only: the app never compiles any of it (Vision stays out of the iOS target).
#if os(macOS)
import CoreGraphics
import CoreImage
import CoreText
import Foundation
import ImageIO
import Metal
import simd
import UniformTypeIdentifiers
import Vision

public enum ChartToolError: Error, LocalizedError, Equatable {
    case noShots
    case processedKind
    case processed(file: String)
    case noIdentity(file: String)
    case noChart(file: String)
    case badCorners(file: String)
    case outsideImage(file: String)
    case clipped(file: String, patch: Int)
    case tooDark(file: String)
    case mixed(file: String, what: String)
    case badFit
    case unreadableProfiles(path: String)

    public var errorDescription: String? {
        switch self {
        case .noShots: "No chart photos were given."
        case .processedKind: "A processed picture is never profiled; use --kind sensorRAW or --kind proRAW."
        case .processed(let f): "\(f) is a processed picture, not a RAW; processed pictures are never profiled."
        case .noIdentity(let f): "\(f) has no camera model or lens name in its metadata, so it cannot be matched to a profile."
        case .noChart(let f): "\(f): no chart was found. Keep the whole chart in frame and landscape, or give its corners with --corners."
        case .badCorners(let f): "\(f): the corners must be four finite points."
        case .outsideImage(let f): "\(f): the chart, or some of its patches, lies outside the picture."
        case .clipped(let f, let p): "\(f): patch \(p) is clipped (a channel is at 98% of full scale or more). Lower the exposure and shoot again."
        case .tooDark(let f): "\(f): the grey patches 20 to 23 are black, so the shot cannot be neutralised."
        case .mixed(let f, let what): "\(f) differs from the first shot in \(what); one run measures one model, one lens and one kind of RAW."
        case .badFit: "The fit did not produce a usable matrix."
        case .unreadableProfiles(let p): "The profiles file at \(p) is not a readable profile list; it was left as it is."
        }
    }
}

/// One decoded chart photo: linear Display P3, top row at the top, with the identity its profile is stored under.
public struct ChartShot {
    public var url: URL
    public var image: CIImage
    public var model: String
    public var lens: String
    public var kind: Source
    public init(url: URL, image: CIImage, model: String, lens: String, kind: Source) {
        self.url = url; self.image = image; self.model = model; self.lens = lens; self.kind = kind
    }
}

public enum ChartTool {
    /// Finds the chart's four outer corners (pixels of the picture, y down, clockwise from top-left) in a display-encoded picture, or nil.
    public typealias Detector = (CGImage) -> [CGPoint]?

    private static let linearP3 = CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3)!
    private static let displayP3 = CGColorSpace(name: CGColorSpace.displayP3)!

    // MARK: Loading

    /// Decodes a RAW uncorrected (no profile list, so a fit never stacks on an existing profile).
    public static func load(_ url: URL, kind: Source?) throws -> ChartShot {
        let name = url.lastPathComponent
        guard !RawDecoder.isProcessed(url) else { throw ChartToolError.processed(file: name) }
        guard let id = CameraProfiles.identity(of: url, kind: kind) else { throw ChartToolError.noIdentity(file: name) }
        let decoder = RawDecoder(gpu: try GPU.shared(), profiles: [])
        let linear = try decoder.decode(url, .init(kind: id.kind))
        return ChartShot(url: url, image: ciImage(linear), model: id.model, lens: id.lens, kind: id.kind)
    }

    /// The decoder's texture holds the top row first; Core Image reads row 0 as the bottom, so flip it upright.
    static func ciImage(_ linear: LinearImage) -> CIImage {
        CIImage(mtlTexture: linear.texture, options: [.colorSpace: linearP3])!.oriented(.downMirrored)
    }

    // MARK: Finding

    /// Vision's rectangle detection: the largest rectangle that is landscape with aspect 1.4–1.6 is the chart's outer black frame.
    public static func detectFrame(_ picture: CGImage) -> [CGPoint]? {
        let request = VNDetectRectanglesRequest()
        request.minimumAspectRatio = 0.5
        request.maximumAspectRatio = 1
        request.minimumSize = 0.2
        request.minimumConfidence = 0.3
        request.maximumObservations = 0
        request.quadratureTolerance = 30
        guard (try? VNImageRequestHandler(cgImage: picture).perform([request])) != nil, let found = request.results else { return nil }
        let w = Double(picture.width), h = Double(picture.height)
        func px(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * w, y: (1 - p.y) * h) }
        func dist(_ a: CGPoint, _ b: CGPoint) -> Double { hypot(a.x - b.x, a.y - b.y) }
        let quads = found.map { [px($0.topLeft), px($0.topRight), px($0.bottomRight), px($0.bottomLeft)] }
        func area(_ q: [CGPoint]) -> Double {
            abs((0..<4).reduce(0) { $0 + q[$1].x * q[($1 + 1) % 4].y - q[($1 + 1) % 4].x * q[$1].y }) / 2
        }
        func aspect(_ q: [CGPoint]) -> Double { (dist(q[0], q[1]) + dist(q[3], q[2])) / (dist(q[0], q[3]) + dist(q[1], q[2])) }
        return quads.filter { (1.4...1.6).contains(aspect($0)) }.max { area($0) < area($1) }
    }

    /// The 24 sampled squares, each as four points (top-left, top-right, bottom-right, bottom-left of the patch).
    static func cells(_ corners: [CGPoint]) -> [[CGPoint]] {
        let c = ColourChart.patchCentres(corners: corners)
        let u = CGPoint(x: c[1].x - c[0].x, y: c[1].y - c[0].y), v = CGPoint(x: c[6].x - c[0].x, y: c[6].y - c[0].y)
        let h = ColourChart.sampleShare / 2
        let signs: [(Double, Double)] = [(-1, -1), (1, -1), (1, 1), (-1, 1)]
        return c.map { p -> [CGPoint] in
            signs.map { s -> CGPoint in
                let a = s.0 * h, b = s.1 * h
                return CGPoint(x: p.x + a * u.x + b * v.x, y: p.y + a * u.y + b * v.y)
            }
        }
    }

    // MARK: Measuring one shot

    /// Finds (or takes) the chart, writes the overlay, and returns the 24 mean samples.
    /// Everything that would trip a precondition in `ColourChart` is rejected here first.
    public static func measure(_ shot: ChartShot, corners given: [CGPoint]?, detect: Detector, overlay: URL?) throws -> [SIMD3<Double>] {
        let name = shot.url.lastPathComponent
        let extent = shot.image.extent
        guard let picture = display(shot.image) else { throw ChartToolError.noChart(file: name) }
        var corners = given
        if corners == nil { corners = detect(picture) }
        guard let corners else {
            if let overlay { try writeOverlay(picture, corners: nil, to: overlay) }
            throw ChartToolError.noChart(file: name)
        }
        guard corners.count == 4, corners.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else { throw ChartToolError.badCorners(file: name) }
        if let overlay { try writeOverlay(picture, corners: corners, to: overlay) }
        let inside = (corners + cells(corners).flatMap { $0 }).allSatisfy { (0...extent.width).contains($0.x) && (0...extent.height).contains($0.y) }
        guard inside else { throw ChartToolError.outsideImage(file: name) }
        let samples: [SIMD3<Double>]
        do { samples = try ColourChart.sample(shot.image, corners: corners) } catch ChartError.clipped(let patch) {
            throw ChartToolError.clipped(file: name, patch: patch)
        } catch { throw ChartToolError.outsideImage(file: name) }
        guard (19...22).allSatisfy({ samples[$0].x > 1e-4 && samples[$0].y > 1e-4 && samples[$0].z > 1e-4 }) else { throw ChartToolError.tooDark(file: name) }
        return samples
    }

    // MARK: Overlay

    /// The picture as a viewer would show it: Display P3, gamma encoded, same pixel size as the image.
    static func display(_ image: CIImage) -> CGImage? {
        CIContext().createCGImage(image, from: image.extent, format: .RGBA8, colorSpace: displayP3)
    }

    /// `picture` with the chart's frame and each sampled square outlined and numbered 1–24, as a PNG.
    static func writeOverlay(_ picture: CGImage, corners: [CGPoint]?, to url: URL) throws {
        let w = picture.width, h = picture.height
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: displayP3,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { throw ChartToolError.badFit }
        ctx.draw(picture, in: CGRect(x: 0, y: 0, width: w, height: h))
        if let corners {
            func flip(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x, y: Double(h) - p.y) }
            let line = max(2, Double(max(w, h)) / 700)
            ctx.setLineWidth(line)
            ctx.setStrokeColor(CGColor(red: 0, green: 1, blue: 1, alpha: 1))
            ctx.addLines(between: (corners + [corners[0]]).map(flip)); ctx.strokePath()
            let pitch = hypot(corners[1].x - corners[0].x, corners[1].y - corners[0].y) / 6.5
            let font = CTFontCreateWithName("Helvetica-Bold" as CFString, max(10, pitch * 0.2), nil)
            for (i, quad) in cells(corners).enumerated() {
                ctx.setStrokeColor(CGColor(red: 1, green: 0.1, blue: 0.1, alpha: 1))
                ctx.addLines(between: (quad + [quad[0]]).map(flip)); ctx.strokePath()
                let text = NSAttributedString(string: "\(i + 1)", attributes: [
                    NSAttributedString.Key(kCTFontAttributeName as String): font,
                    NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true])
                ctx.setFillColor(CGColor(red: 1, green: 1, blue: 0, alpha: 1))
                let at = flip(quad[0])
                ctx.textPosition = CGPoint(x: at.x + line * 2, y: at.y - pitch * 0.2 - line)
                CTLineDraw(CTLineCreateWithAttributedString(text), ctx)
            }
        }
        guard let out = ctx.makeImage(), let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
        else { throw ChartToolError.badFit }
        CGImageDestinationAddImage(dest, out, nil)
        guard CGImageDestinationFinalize(dest) else { throw ChartToolError.badFit }
    }

    /// `<dng>.chart.png`, beside the file.
    public static func overlayURL(for url: URL) -> URL { URL(fileURLWithPath: url.path + ".chart.png") }

    // MARK: The profile list

    /// Replaces the entry for (model, lens, kind) or adds it, sorted by model, then lens, then kind.
    public static func merge(_ profile: CameraProfile, into list: [CameraProfile]) -> [CameraProfile] {
        var out = list.filter { !($0.model == profile.model && $0.lens == profile.lens && $0.kind == profile.kind) }
        out.append(profile)
        return out.sorted { ($0.model, $0.lens, $0.kind.rawValue) < ($1.model, $1.lens, $1.kind.rawValue) }
    }

    /// Pretty-printed, keys sorted, one trailing newline.
    public static func encode(_ list: [CameraProfile]) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(list) + Data("\n".utf8)
    }

    static func day(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.calendar = Calendar(identifier: .gregorian); f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }

    // MARK: The run

    /// Measures every shot, fits one matrix, prints the report and (unless `dryRun`) merges the entry into `profiles`.
    /// The file is written only after every shot has succeeded; any throw leaves it untouched.
    @discardableResult
    public static func run(_ files: [URL], kind: Source? = nil, corners: [CGPoint]? = nil, profiles: URL, dryRun: Bool = false,
                           today: Date = Date(), load: (URL, Source?) throws -> ChartShot = { try ChartTool.load($0, kind: $1) },
                           detect: Detector = ChartTool.detectFrame, out: (String) -> Void = { print($0) }) throws -> CameraProfile {
        guard !files.isEmpty else { throw ChartToolError.noShots }
        guard kind != .processed else { throw ChartToolError.processedKind }
        var first: ChartShot?
        var samples: [[SIMD3<Double>]] = []
        for file in files {
            let shot = try load(file, kind)
            let name = file.lastPathComponent
            guard shot.kind != .processed else { throw ChartToolError.processed(file: name) }
            if let first {
                if shot.model != first.model { throw ChartToolError.mixed(file: name, what: "model (\(shot.model), not \(first.model))") }
                if shot.lens != first.lens { throw ChartToolError.mixed(file: name, what: "lens (\(shot.lens), not \(first.lens))") }
                if shot.kind != first.kind { throw ChartToolError.mixed(file: name, what: "kind (\(shot.kind.rawValue), not \(first.kind.rawValue))") }
            } else {
                first = shot
                out("\(shot.model) · \(shot.lens) · \(shot.kind.rawValue) (\(kind == nil ? "from the file" : "from --kind"))")
            }
            samples.append(try measure(shot, corners: corners, detect: detect, overlay: overlayURL(for: file)))
        }
        let fit = ColourChart.fit(samples)
        guard let first, fit.meanDeltaE.isFinite, fit.worstDeltaE.isFinite, [fit.matrix.columns.0, fit.matrix.columns.1, fit.matrix.columns.2].allSatisfy({ $0.x.isFinite && $0.y.isFinite && $0.z.isFinite })
        else { throw ChartToolError.badFit }
        let m = fit.matrix
        let profile = CameraProfile(model: first.model, lens: first.lens, kind: first.kind,
                                    matrix: (0..<3).flatMap { r in (0..<3).map { c in m[c][r] } },
                                    meanDeltaE: fit.meanDeltaE, worstDeltaE: fit.worstDeltaE, shots: files.count, fitted: day(today))
        report(files.map(\.lastPathComponent), samples, fit).forEach(out)
        guard !dryRun else { out("Dry run: \(profiles.lastPathComponent) not written."); return profile }
        var list: [CameraProfile] = []
        if FileManager.default.fileExists(atPath: profiles.path) {
            guard let data = try? Data(contentsOf: profiles), let decoded = try? JSONDecoder().decode([CameraProfile].self, from: data)
            else { throw ChartToolError.unreadableProfiles(path: profiles.path) }
            list = decoded
        }
        try encode(merge(profile, into: list)).write(to: profiles, options: .atomic)
        out("Wrote the entry for \(profile.model) · \(profile.lens) · \(profile.kind.rawValue) to \(profiles.path)")
        return profile
    }

    // MARK: The printed table

    /// Per shot: patch, reference Lab, measured Lab (after the shot's grey gain and the fitted matrix), ΔE 2000; then the totals.
    static func report(_ names: [String], _ samples: [[SIMD3<Double>]], _ fit: ChartFit) -> [String] {
        func f(_ v: Double, _ w: Int = 7) -> String { String(repeating: " ", count: max(0, w - String(format: "%.2f", v).count)) + String(format: "%.2f", v) }
        var lines: [String] = []
        for (s, shot) in samples.enumerated() {
            let gain = ColourChart.neutralGain(shot)
            lines.append("")
            lines.append("\(names[s])")
            lines.append(" #   reference L a b             measured L a b                ΔE")
            for p in 0..<24 {
                let r = ColourChart.reference[p], m = ColourChart.lab(linearP3: fit.matrix * (gain * shot[p]))
                lines.append((p + 1 < 10 ? " " : "") + "\(p + 1)   \(f(r.x)) \(f(r.y)) \(f(r.z))   \(f(m.x)) \(f(m.y)) \(f(m.z))   \(f(fit.perPatch[s][p], 6))")
            }
        }
        lines.append("")
        lines.append("Mean ΔE \(f(fit.meanDeltaE, 0)), worst ΔE \(f(fit.worstDeltaE, 0)) over \(samples.count) shot\(samples.count == 1 ? "" : "s")")
        return lines
    }
}
#endif
