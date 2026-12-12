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
    case orientation(file: String)
    case notNeutral(file: String, rg: Double, bg: Double)
    case cornersNeedOneShot
    case cannotWriteOverlay(path: String)
    case duplicate(file: String)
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
        case .orientation(let f): "\(f): the chart looks upside down or mirrored. Check --corners: clockwise from the brown patch's corner."
        case .notNeutral(let f, let rg, let bg):
            "\(f): the light is not neutral enough (R/G \(String(format: "%.2f", rg)), B/G \(String(format: "%.2f", bg))); shoot in daylight with white balance set to the grey card"
        case .cornersNeedOneShot: "--corners fits one framing; give it with a single photo, or leave it out so each shot's chart is found."
        case .cannotWriteOverlay(let p): "The overlay picture \(p) could not be written."
        case .duplicate(let f): "\(f) was given twice; each shot counts once."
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
    public static func load(_ url: URL, kind: Source) throws -> ChartShot {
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
    ///
    /// Vision labels a rectangle's corners by their position in the image (top-left is whatever corner is highest and leftmost),
    /// not by the chart's own orientation, so a chart shot upside down or mirrored arrives with its corners in the wrong order and
    /// would be read as 24 wrong patches. The grey row is the check: patches 19 to 24 must fall in luminance. A detected quad is
    /// tried in its four orientations (as found, turned 180°, and the two mirrors) and the first that passes is kept.
    /// Given `--corners` are trusted only if they run clockwise (y down) and pass the same check.
    public static func measure(_ shot: ChartShot, corners given: [CGPoint]?, detect: Detector, overlay: URL?) throws -> [SIMD3<Double>] {
        try measure(shot.image, name: shot.url.lastPathComponent, corners: given, detect: detect, overlay: overlay)
    }

    /// As above, on any linear Display P3 picture (top row at the top), `name` labelling the errors: the film tool measures a scan's positive.
    public static func measure(_ image: CIImage, name: String, corners given: [CGPoint]?, detect: Detector, overlay: URL?) throws -> [SIMD3<Double>] {
        try located(image, name: name, corners: given, detect: detect, overlay: overlay).samples
    }

    /// As above, with the corners the samples were read at (in the chart's own orientation), for sampling another picture of the same scene.
    static func located(_ image: CIImage, name: String, corners given: [CGPoint]?, detect: Detector, overlay: URL?) throws
        -> (samples: [SIMD3<Double>], corners: [CGPoint]) {
        let extent = image.extent
        guard let picture = display(image) else { throw ChartToolError.noChart(file: name) }
        var found = given
        if found == nil { found = detect(picture) }
        guard let found else {
            if let overlay { try writeOverlay(picture, corners: nil, to: overlay) }
            throw ChartToolError.noChart(file: name)
        }
        guard found.count == 4, found.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else { throw ChartToolError.badCorners(file: name) }
        let candidates = given != nil ? [found] : [[0, 1, 2, 3], [2, 3, 0, 1], [1, 0, 3, 2], [3, 2, 1, 0]].map { $0.map { found[$0] } }
        func inside(_ c: [CGPoint]) -> Bool {
            (c + cells(c).flatMap { $0 }).allSatisfy { (0...extent.width).contains($0.x) && (0...extent.height).contains($0.y) }
        }
        var chosen = candidates[0], result: [SIMD3<Double>]?, failure: Error = ChartToolError.orientation(file: name)
        if given != nil && !isClockwise(found) {
            // leave failure as the orientation error
        } else if inside(candidates[0]) {
            for c in candidates {
                do {
                    let s = try ColourChart.sample(image, corners: c)
                    if s.allSatisfy({ max($0.x, $0.y, $0.z) <= 1e-4 }) { failure = ChartToolError.tooDark(file: name); break }
                    if greysFall(s) { chosen = c; result = s; break }
                } catch ChartError.clipped(let patch) {
                    if c == candidates[0] { failure = ChartToolError.clipped(file: name, patch: patch) }
                } catch ChartError.corners { failure = ChartToolError.badCorners(file: name); break }
            }
        } else { failure = ChartToolError.outsideImage(file: name) }
        if let overlay { try writeOverlay(picture, corners: chosen, to: overlay) }
        guard let samples = result else { throw failure }
        guard (19...22).allSatisfy({ samples[$0].x > 1e-4 && samples[$0].y > 1e-4 && samples[$0].z > 1e-4 }) else { throw ChartToolError.tooDark(file: name) }
        return (samples, chosen)
    }

    /// Clockwise in y-down picture coordinates (a positive shoelace sum).
    static func isClockwise(_ k: [CGPoint]) -> Bool {
        (0..<4).reduce(0) { $0 + k[$1].x * k[($1 + 1) % 4].y - k[($1 + 1) % 4].x * k[$1].y } > 0
    }

    /// Patches 19 to 24 (white to black) fall in linear-P3 luminance, before any gain.
    static func greysFall(_ s: [SIMD3<Double>]) -> Bool {
        let y = s.map { 0.2126 * $0.x + 0.7152 * $0.y + 0.0722 * $0.z }
        return (18..<23).allSatisfy { y[$0] > y[$0 + 1] }
    }

    // MARK: Overlay

    /// The picture as a viewer would show it: Display P3, gamma encoded, same pixel size as the image.
    static func display(_ image: CIImage) -> CGImage? {
        CIContext().createCGImage(image, from: image.extent, format: .RGBA8, colorSpace: displayP3)
    }

    /// `picture` with the chart's frame and each sampled square outlined and numbered 1–24, as a PNG.
    static func writeOverlay(_ picture: CGImage, corners: [CGPoint]?, to url: URL) throws {
        let w = picture.width, h = picture.height
        let failed = ChartToolError.cannotWriteOverlay(path: url.path)
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: displayP3,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { throw failed }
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
        else { throw failed }
        CGImageDestinationAddImage(dest, out, nil)
        guard CGImageDestinationFinalize(dest) else { throw failed }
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
    public static func encode<Entry: Encodable>(_ list: [Entry]) throws -> Data {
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

    public static let checkOverlays = "Check every .chart.png before committing: patch 1 is the brown patch at the top left, and each outlined square sits inside its patch."

    /// Measures every shot, fits one matrix, prints the report and (unless `dryRun`) merges the entry into `profiles`.
    /// The file is written only after every shot has succeeded; any throw leaves it untouched.
    @discardableResult
    public static func run(_ files: [URL], kind: Source, corners: [CGPoint]? = nil, profiles: URL, dryRun: Bool = false,
                           today: Date = Date(), load: (URL, Source) throws -> ChartShot = { try ChartTool.load($0, kind: $1) },
                           detect: Detector = ChartTool.detectFrame, out: (String) -> Void = { print($0) }) throws -> CameraProfile {
        guard !files.isEmpty else { throw ChartToolError.noShots }
        guard kind != .processed else { throw ChartToolError.processedKind }
        guard corners == nil || files.count == 1 else { throw ChartToolError.cornersNeedOneShot }
        var seen = Set<String>()
        for file in files where !seen.insert(file.standardizedFileURL.path).inserted { throw ChartToolError.duplicate(file: file.lastPathComponent) }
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
                out("\(shot.model) · \(shot.lens) · \(shot.kind.rawValue) (from --kind)")
            }
            let measured = try measure(shot, corners: corners, detect: detect, overlay: overlayURL(for: file))
            let (rg, bg) = greyRatios(measured)
            guard abs(rg - 1) <= 0.05, abs(bg - 1) <= 0.05 else { throw ChartToolError.notNeutral(file: name, rg: rg, bg: bg) }
            samples.append(measured)
        }
        let fit = ColourChart.fit(samples)
        guard let first, fit.meanDeltaE.isFinite, fit.worstDeltaE.isFinite, [fit.matrix.columns.0, fit.matrix.columns.1, fit.matrix.columns.2].allSatisfy({ $0.x.isFinite && $0.y.isFinite && $0.z.isFinite })
        else { throw ChartToolError.badFit }
        let m = fit.matrix
        let profile = CameraProfile(model: first.model, lens: first.lens, kind: first.kind,
                                    matrix: (0..<3).flatMap { r in (0..<3).map { c in m[c][r] } },
                                    meanDeltaE: fit.meanDeltaE, worstDeltaE: fit.worstDeltaE, shots: files.count, fitted: day(today))
        report(files.map(\.lastPathComponent), samples, fit).forEach(out)
        out("")
        files.forEach { out(overlayURL(for: $0).path) }
        out(checkOverlays)
        guard !dryRun else { out("Dry run: \(profiles.lastPathComponent) not written."); return profile }
        var list: [CameraProfile] = []
        if !FileManager.default.fileExists(atPath: profiles.path) { out("Creating \(profiles.path)") }
        if FileManager.default.fileExists(atPath: profiles.path) {
            guard let data = try? Data(contentsOf: profiles), let decoded = try? JSONDecoder().decode([CameraProfile].self, from: data)
            else { throw ChartToolError.unreadableProfiles(path: profiles.path) }
            list = decoded
        }
        try encode(merge(profile, into: list)).write(to: profiles, options: .atomic)
        out("Wrote the entry for \(profile.model) · \(profile.lens) · \(profile.kind.rawValue) to \(profiles.path)")
        return profile
    }

    /// The shot's grey gain (patches 20 to 23) normalised to green: R/G and B/G. 1 and 1 is a neutral light.
    static func greyRatios(_ shot: [SIMD3<Double>]) -> (rg: Double, bg: Double) {
        let g = ColourChart.neutralGain(shot)
        return (g.x / g.y, g.z / g.y)
    }

    // MARK: The printed table

    /// Per shot: patch, reference Lab, measured Lab (after the shot's grey gain and the fitted matrix), ΔE 2000; then the totals.
    static func report(_ names: [String], _ samples: [[SIMD3<Double>]], _ fit: ChartFit) -> [String] {
        func f(_ v: Double, _ w: Int = 7) -> String { String(repeating: " ", count: max(0, w - String(format: "%.2f", v).count)) + String(format: "%.2f", v) }
        var lines: [String] = []
        for (s, shot) in samples.enumerated() {
            let gain = ColourChart.neutralGain(shot)
            lines.append("")
            let (rg, bg) = greyRatios(shot)
            lines.append("\(names[s])   grey gain R/G \(String(format: "%.2f", rg)), B/G \(String(format: "%.2f", bg))")
            lines.append(" #   reference L a b          measured (after grey gain)    ΔE")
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
