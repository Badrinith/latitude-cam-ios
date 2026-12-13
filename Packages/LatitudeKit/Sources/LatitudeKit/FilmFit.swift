// Fitting a film to its chart (calls 4 and 5): a scan's density, the fit of S and C, the leave-one-out check and the merge.
// The arithmetic is plain Swift; reading TIFFs and finding the chart (ChartTool, Vision) are Mac only.
import Foundation
import simd

/// The result of fitting one `FilmModel` to three or more frames of the chart, checked leave-one-out.
public struct FilmFit: Sendable {
    /// From the fit on every frame, row-major, rows summing to 1.
    public var sensitivity: [Double], dye: [Double]
    /// Per held-out frame: its exposure (stops, found with S and C held), and its 24 grey-matched predictions and measurements
    /// (linear Display P3) and ΔE 2000.
    public var stops: [Double]
    public var predicted: [[SIMD3<Double>]], measured: [[SIMD3<Double>]], perPatch: [[Double]]
    /// Over every held-out patch.
    public var meanDeltaE: Double, worstDeltaE: Double
    /// The fit on every frame, measured on those same frames: what leave-one-out is honest against.
    public var inSampleMeanDeltaE: Double

    public static let passMean = 3.0, passWorst = 6.0
    /// The mark: mean ≤ 3 and worst ≤ 6 (false for NaN).
    public var passed: Bool { meanDeltaE <= Self.passMean && worstDeltaE <= Self.passWorst }

    /// Density above base: D = −log10(max(scan / base, 1e-6)).
    public static func density(_ scan: Double, base: Double) -> Double { -log10(max(scan / base, 1e-6)) }

    /// A row-major 3x3 from six free entries; the third of each row is 1 minus the other two.
    static func rows(_ p: ArraySlice<Double>) -> [Double] {
        let p = Array(p)
        return [p[0], p[1], 1 - p[0] - p[1], p[2], p[3], 1 - p[2] - p[3], p[4], p[5], 1 - p[4] - p[5]]
    }

    /// The phase 5 grey match: the diagonal gain that brings patches 20–23 onto the reference greys.
    static func greyMatched(_ shot: [SIMD3<Double>]) -> [SIMD3<Double>] {
        let g = ColourChart.neutralGain(shot)
        return shot.map { $0 * g }
    }

    /// The model's print of the reference chart exposed `stops` off, grey-matched.
    static func predict(_ m: FilmModel, _ table: [Double], _ gamma: Double, stops: Double) -> [SIMD3<Double>] {
        let k = pow(2, stops)
        return greyMatched(ColourChart.referenceLinear.map { m.apply($0 * k, strength: 1, table: table, gamma: gamma) })
    }

    /// ΔE 2000 between grey-matched values in the scan's linear primaries, taken to linear Display P3 by `toP3` first:
    /// an honest colour error whatever the scanner's channels.
    static func deltaE(_ a: [SIMD3<Double>], _ b: [SIMD3<Double>], _ toP3: simd_double3x3) -> [Double] {
        zip(a, b).map { MatchFigure.deltaE2000(ColourChart.lab(linearP3: toP3 * $0), ColourChart.lab(linearP3: toP3 * $1)) }
    }

    static func mean(_ v: [Double]) -> Double { v.reduce(0, +) / Double(v.count) }

    /// Phase 5's Nelder–Mead, restarted from its own best until a restart gains nothing: one run's steps are too few for 15 parameters.
    static func minimise(_ start: [Double], _ f: ([Double]) -> Double) -> [Double] {
        var x = start, v = f(x)
        for _ in 0..<30 {
            let y = ColourChart.nelderMead(x, f), w = f(y)
            guard w < v - 1e-9 else { break }
            x = y; v = w
        }
        return x
    }

    static func model(_ curves: FilmModel.Curves, s: [Double], c: [Double]) -> FilmModel {
        FilmModel(stockID: "", realName: "", cleared: false, dataSheet: "", curves: curves, sensitivity: s, dye: c,
                  meanDeltaE: 0, worstDeltaE: 0, shots: 0, passed: false, fitted: "")
    }

    /// S, C (six free entries each, from identity) and one exposure per frame (from `stops`), minimising the mean ΔE 2000
    /// between the model's grey-matched print and each grey-matched frame.
    static func fit(_ curves: FilmModel.Curves, _ frames: [[SIMD3<Double>]], _ toP3: [simd_double3x3], stops: [Double])
        -> (model: FilmModel, stops: [Double], meanDeltaE: Double) {
        let blank = model(curves, s: [], c: [])
        let table = blank.table().map(Double.init), gamma = FilmModel.gamma(table)
        func cost(_ p: [Double]) -> Double {
            let m = model(curves, s: rows(p[0..<6]), c: rows(p[6..<12]))
            return mean(frames.indices.flatMap { deltaE(predict(m, table, gamma, stops: p[12 + $0]), frames[$0], toP3[$0]) })
        }
        let identity: [Double] = [1, 0, 0, 1, 0, 0]
        let best = minimise(identity + identity + stops, cost)
        return (model(curves, s: rows(best[0..<6]), c: rows(best[6..<12])), Array(best[12...]), cost(best))
    }

    /// Fits on every frame for S and C; then, for each frame, fits on the others and predicts it (its exposure found alone).
    /// `frames` are the measured positives (24 patches each) in their scans' linear primaries, `toP3` each scan's matrix to linear
    /// Display P3 (identity for scans read as P3); `stops` the starting exposure per frame.
    public static func check(curves: FilmModel.Curves, frames: [[SIMD3<Double>]], toP3: [simd_double3x3]? = nil, stops: [Double]) -> FilmFit {
        let toP3 = toP3 ?? Array(repeating: matrix_identity_double3x3, count: frames.count)
        precondition(frames.count >= 2 && frames.count == stops.count && frames.count == toP3.count && frames.allSatisfy { $0.count == 24 })
        let measured = frames.map(greyMatched)
        let (all, _, inSample) = fit(curves, measured, toP3, stops: stops)
        let table = all.table().map(Double.init), gamma = FilmModel.gamma(table)
        var out = FilmFit(sensitivity: all.sensitivity, dye: all.dye, stops: [], predicted: [], measured: measured.indices.map { f in measured[f].map { toP3[f] * $0 } }, perPatch: [],
                          meanDeltaE: 0, worstDeltaE: 0, inSampleMeanDeltaE: inSample)
        for held in frames.indices {
            let others = frames.indices.filter { $0 != held }
            let m = fit(curves, others.map { measured[$0] }, others.map { toP3[$0] }, stops: others.map { stops[$0] }).model
            let k = minimise([stops[held]]) { mean(deltaE(predict(m, table, gamma, stops: $0[0]), measured[held], toP3[held])) }[0]
            let p = predict(m, table, gamma, stops: k)
            out.stops.append(k); out.predicted.append(p.map { toP3[held] * $0 }); out.perPatch.append(deltaE(p, measured[held], toP3[held]))
        }
        let every = out.perPatch.flatMap { $0 }
        out.meanDeltaE = mean(every)
        out.worstDeltaE = every.max() ?? .nan
        return out
    }

    /// Replaces the stock's entry or adds it, sorted by stock id. A refit keeps the existing entry's `cleared`; a new one is not cleared.
    public static func merge(_ entry: FilmModel, into list: [FilmModel]) -> [FilmModel] {
        var entry = entry
        entry.cleared = list.first { $0.stockID == entry.stockID }?.cleared ?? false
        return (list.filter { $0.stockID != entry.stockID } + [entry]).sorted { $0.stockID < $1.stockID }
    }
}

#if os(macOS)
import CoreGraphics
import CoreImage
import ImageIO

public enum FilmToolError: Error, LocalizedError, Equatable {
    case tooFewFrames(Int)
    case duplicate(file: String)
    case unknownStock(String)
    case perFrame(option: String, frames: Int)
    case unreadableCurves(path: String)
    case badCurves(path: String)
    case unreadableModels(path: String)
    case unreadable(file: String)
    case untagged(file: String)
    case baseOffImage(file: String)
    case baseNotPositive(file: String)
    case clipped(file: String)
    case whiteOff(file: String)
    case badFit

    public var errorDescription: String? {
        switch self {
        case .tooFewFrames(let n): "\(n) frame\(n == 1 ? " was" : "s were") given; the check needs 3 or more frames of the chart (−1, 0 and +1 stops)."
        case .duplicate(let f): "\(f) was given twice; each frame counts once."
        case .unknownStock(let id): "Unknown stock id \"\(id)\"; it must be one of \(FilmStock.base.map(\.id).joined(separator: ", "))."
        case .perFrame(let o, let n): o == "--bracket" ? "--bracket needs one number per frame (\(n))." : "\(o) must be given once, or once per frame (\(n))."
        case .unreadableCurves(let p): "\(p) is not a readable curves entry: { realName, dataSheet, curves: { r, g, b: [[logH, D], …] } }."
        case .badCurves(let p): "\(p): each curve needs 4 or more finite [logH, D] points with logH strictly increasing, and the green curve must rise at mid grey (γ ≥ 0.1)."
        case .unreadableModels(let p): "The models file at \(p) is not a readable model list; it was left as it is."
        case .unreadable(let f): "\(f) cannot be read as an image."
        case .untagged(let f): "\(f) has no embedded colour profile, so its light is unknown; give --assume-linear if its values are linear."
        case .baseOffImage(let f): "\(f): the --base rectangle is empty or lies off the image."
        case .baseNotPositive(let f): "\(f): the base reads 0 or less in a channel; --base must cover clear, unexposed film (the rebate)."
        case .clipped(let f): "\(f): the scan is clipped (the rebate or a patch reads white); ask the lab for a flat scan with headroom"
        case .whiteOff(let f): "\(f): its colour profile does not carry white to white, so its colours cannot be compared."
        case .badFit: "The fit did not produce usable matrices."
        }
    }
}

extension FilmFit {
    private static let linearP3 = CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3)!

    /// A scan decoded to linear light in its own primaries (the scanner's channels): RGBA floats, top row first.
    struct Scan {
        var width: Int, height: Int, pixels: [Float]
        /// The scan's linear primaries to linear Display P3 (identity when read as linear P3).
        var toP3 = matrix_identity_double3x3
    }

    /// Decodes through the embedded colour profile to the linearized form of the file's own colour space, so density is taken
    /// per scanner channel and C's mixing models dye crosstalk as the scanner saw it. An untagged file is read as linear in its own
    /// channels only when `assumeLinear` says so.
    static func loadScan(_ url: URL, assumeLinear: Bool) throws -> Scan {
        let name = url.lastPathComponent
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), var image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { throw FilmToolError.unreadable(file: name) }
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let own: CGColorSpace
        if properties?[kCGImagePropertyProfileName] == nil {
            // Tagged linear P3 and rendered to linear P3: no conversion, the file's own channel values.
            guard assumeLinear, let linear = image.copy(colorSpace: linearP3) else { throw FilmToolError.untagged(file: name) }
            image = linear; own = linearP3
        } else {
            guard let space = image.colorSpace, let linear = CGColorSpaceCreateLinearized(space) else { throw FilmToolError.unreadable(file: name) }
            own = linear
        }
        let w = image.width, h = image.height
        var pixels = [Float](repeating: 0, count: w * h * 4)
        let context = CIContext(options: [.workingColorSpace: linearP3, .outputColorSpace: own])
        pixels.withUnsafeMutableBytes {
            context.render(CIImage(cgImage: image), toBitmap: $0.baseAddress!, rowBytes: w * 16, bounds: CGRect(x: 0, y: 0, width: w, height: h),
                           format: .RGBAf, colorSpace: own)
        }
        return Scan(width: w, height: h, pixels: pixels, toP3: try toP3(from: own, file: name))
    }

    /// The 3x3 taking `space` to linear Display P3: the three unit primaries rendered through Core Image's colour management.
    /// White must come out white (within 1e-3), as ICC adaptation makes it.
    static func toP3(from space: CGColorSpace, file: String) throws -> simd_double3x3 {
        var px: [Float] = [1, 0, 0, 1, 0, 1, 0, 1, 0, 0, 1, 1], out = [Float](repeating: 0, count: 12)
        let unit = CIImage(bitmapData: Data(bytes: &px, count: 48), bytesPerRow: 48, size: CGSize(width: 3, height: 1), format: .RGBAf, colorSpace: space)
        let context = CIContext(options: [.workingColorSpace: linearP3, .outputColorSpace: linearP3])
        out.withUnsafeMutableBytes {
            context.render(unit, toBitmap: $0.baseAddress!, rowBytes: 48, bounds: CGRect(x: 0, y: 0, width: 3, height: 1), format: .RGBAf, colorSpace: linearP3)
        }
        let m = simd_double3x3(columns: (SIMD3(Double(out[0]), Double(out[1]), Double(out[2])), SIMD3(Double(out[4]), Double(out[5]), Double(out[6])),
                                         SIMD3(Double(out[8]), Double(out[9]), Double(out[10]))))
        guard simd_length(m * SIMD3(repeating: 1) - SIMD3(repeating: 1)) < 1e-3 else { throw FilmToolError.whiteOff(file: file) }
        return m
    }

    /// The mean of `rect` (pixels, y down) per channel: the unexposed film's own transmittance.
    static func base(_ scan: Scan, _ rect: CGRect, file: String) throws -> SIMD3<Double> {
        let r = rect.standardized
        guard [r.minX, r.minY, r.maxX, r.maxY].allSatisfy(\.isFinite), r.minX >= 0, r.minY >= 0,
              r.maxX <= Double(scan.width), r.maxY <= Double(scan.height) else { throw FilmToolError.baseOffImage(file: file) }
        let x0 = Int(r.minX), y0 = Int(r.minY), x1 = Int(r.maxX.rounded(.up)), y1 = Int(r.maxY.rounded(.up))
        guard x1 > x0, y1 > y0 else { throw FilmToolError.baseOffImage(file: file) }
        var sum = SIMD3<Double>(repeating: 0)
        for y in y0..<y1 { for x in x0..<x1 {
            let i = (y * scan.width + x) * 4
            sum += SIMD3(Double(scan.pixels[i]), Double(scan.pixels[i + 1]), Double(scan.pixels[i + 2]))
        } }
        let mean = sum / Double((x1 - x0) * (y1 - y0))
        guard mean.x > 0, mean.y > 0, mean.z > 0 else { throw FilmToolError.baseNotPositive(file: file) }
        guard max(mean.x, mean.y, mean.z) < clip else { throw FilmToolError.clipped(file: file) }
        return mean
    }

    /// A raw scan reading this or more in a channel is clipped.
    static let clip = 0.98

    /// The positive 10^(+D / γ), D clamped to 4, for finding, sampling and the overlay. It is scaled per channel so the 99.9th
    /// percentile of the pixels with real light (raw above 1e-4, so a black carrier edge never sets the scale) reads 0.5, keeping
    /// the chart clear of ChartTool's clipping mark; the samples are put on patch 22 = 0.18 after.
    static func positive(_ scan: Scan, base: SIMD3<Double>, gamma: Double) -> CIImage {
        var px = scan.pixels
        for c in 0..<3 {
            let lit = stride(from: c, to: px.count, by: 4 * 7).filter { px[$0] > 1e-4 }
            for i in stride(from: c, to: px.count, by: 4) { px[i] = Float(pow(10, min(density(Double(px[i]), base: base[c]), 4) / gamma)) }
            let some = (lit.isEmpty ? Array(stride(from: c, to: px.count, by: 4 * 7)) : lit).map { px[$0] }.sorted()
            let top = some[min(some.count - 1, Int(Double(some.count) * 0.999))]
            for i in stride(from: c, to: px.count, by: 4) { px[i] *= 0.5 / top }
        }
        return image(px, scan)
    }

    /// Pixels as a CIImage, tagged linear P3 only so Core Image passes them through unconverted: finding and sampling see the scan's own channels.
    static func image(_ px: [Float], _ scan: Scan) -> CIImage {
        CIImage(bitmapData: Data(bytes: px, count: px.count * 4), bytesPerRow: scan.width * 16,
                size: CGSize(width: scan.width, height: scan.height), format: .RGBAf, colorSpace: linearP3)
    }

    private struct Sheet: Decodable { var realName: String, dataSheet: String, curves: FilmModel.Curves }

    /// Inverts and measures every frame, fits, checks leave-one-out, prints the report and (unless `dryRun`) merges the entry into
    /// `models`, passed or not. Everything is validated first; any throw leaves the models file untouched.
    /// `base` and `corners` hold one value for every frame, or one per frame; `bracket` one starting exposure (stops) per frame.
    @discardableResult
    public static func run(_ files: [URL], stock: String, curves curvesFile: URL, base: [CGRect], corners: [[CGPoint]]? = nil,
                           bracket: [Double]? = nil, models: URL, assumeLinear: Bool = false, dryRun: Bool = false, today: Date = Date(),
                           detect: ChartTool.Detector = ChartTool.detectFrame, out: (String) -> Void = { print($0) }) throws -> FilmModel {
        guard files.count >= 3 else { throw FilmToolError.tooFewFrames(files.count) }
        var seen = Set<String>()
        for file in files where !seen.insert(file.resolvingSymlinksInPath().standardizedFileURL.path).inserted { throw FilmToolError.duplicate(file: file.lastPathComponent) }
        guard FilmStock.base.contains(where: { $0.id == stock }) else { throw FilmToolError.unknownStock(stock) }
        for (option, count) in [("--base", base.count), ("--corners", corners?.count ?? 1)] where count != 1 && count != files.count {
            throw FilmToolError.perFrame(option: option, frames: files.count)
        }
        if let bracket, bracket.count != files.count || !bracket.allSatisfy(\.isFinite) { throw FilmToolError.perFrame(option: "--bracket", frames: files.count) }
        guard let data = try? Data(contentsOf: curvesFile), let sheet = try? JSONDecoder().decode(Sheet.self, from: data)
        else { throw FilmToolError.unreadableCurves(path: curvesFile.path) }
        let identity: [Double] = [1, 0, 0, 0, 1, 0, 0, 0, 1]
        var entry = FilmModel(stockID: stock, realName: sheet.realName, cleared: false, dataSheet: sheet.dataSheet, curves: sheet.curves,
                              sensitivity: identity, dye: identity, meanDeltaE: 0, worstDeltaE: 0, shots: files.count, passed: true,
                              fitted: ChartTool.day(today))
        guard FilmModels.isValid(entry) else { throw FilmToolError.badCurves(path: curvesFile.path) }
        var list: [FilmModel] = []
        let exists = FileManager.default.fileExists(atPath: models.path)
        if exists {
            guard let d = try? Data(contentsOf: models), let decoded = try? JSONDecoder().decode([FilmModel].self, from: d)
            else { throw FilmToolError.unreadableModels(path: models.path) }
            list = decoded
        }

        let gamma = FilmModel.gamma(entry.table().map(Double.init))
        var frames: [[SIMD3<Double>]] = [], toP3: [simd_double3x3] = []
        for (i, file) in files.enumerated() {
            let name = file.lastPathComponent
            let scan = try loadScan(file, assumeLinear: assumeLinear)
            let b = try Self.base(scan, base.count == 1 ? base[0] : base[i], file: name)
            let (s, at) = try ChartTool.located(positive(scan, base: b, gamma: gamma), name: name, corners: corners.map { $0.count == 1 ? $0[0] : $0[i] },
                                                detect: detect, overlay: ChartTool.overlayURL(for: file))
            // The positive is rescaled, so clipping is judged on the raw scan's patches.
            do { _ = try ColourChart.sample(image(scan.pixels, scan), corners: at) } catch ChartError.clipped { throw FilmToolError.clipped(file: name) }
            frames.append(s.map { $0 * SIMD3(repeating: 0.18) / s[21] })
            toP3.append(scan.toP3)
        }

        let check = FilmFit.check(curves: sheet.curves, frames: frames, toP3: toP3, stops: bracket ?? Array(repeating: 0, count: files.count))
        guard (check.sensitivity + check.dye + [check.meanDeltaE, check.worstDeltaE]).allSatisfy(\.isFinite) else { throw FilmToolError.badFit }
        entry.sensitivity = check.sensitivity; entry.dye = check.dye
        entry.meanDeltaE = check.meanDeltaE; entry.worstDeltaE = check.worstDeltaE; entry.passed = check.passed

        report(files.map(\.lastPathComponent), check).forEach(out)
        out("")
        files.forEach { out(ChartTool.overlayURL(for: $0).path) }
        out(ChartTool.checkOverlays)
        let merged = merge(entry, into: list)
        let written = merged.first { $0.stockID == stock }!
        guard !dryRun else { out("Dry run: \(models.lastPathComponent) not written."); return written }
        if !exists { out("Creating \(models.path)") }
        try ChartTool.encode(merged).write(to: models, options: .atomic)
        out("Wrote the entry for \(stock) (\(check.passed ? "passed" : "failed")) to \(models.path)")
        return written
    }

    /// Per held-out frame: patch, measured and predicted Lab (both grey-matched), ΔE 2000; then the figures, the mark, S and C.
    static func report(_ names: [String], _ fit: FilmFit) -> [String] {
        func f(_ v: Double, _ w: Int = 7) -> String { String(repeating: " ", count: max(0, w - String(format: "%.2f", v).count)) + String(format: "%.2f", v) }
        func lab(_ v: SIMD3<Double>) -> String { let l = ColourChart.lab(linearP3: v); return "\(f(l.x)) \(f(l.y)) \(f(l.z))" }
        var lines: [String] = []
        for (n, name) in names.enumerated() {
            lines.append("")
            lines.append("\(name)   held out, predicted by a fit on the others; exposure \(String(format: "%+.2f", fit.stops[n])) stops")
            lines.append(" #   measured L a b           predicted L a b              ΔE")
            for p in 0..<24 {
                lines.append((p + 1 < 10 ? " " : "") + "\(p + 1)   \(lab(fit.measured[n][p]))   \(lab(fit.predicted[n][p]))   \(f(fit.perPatch[n][p], 6))")
            }
        }
        lines.append("")
        lines.append("Leave-one-out mean ΔE \(f(fit.meanDeltaE, 0)), worst ΔE \(f(fit.worstDeltaE, 0)) over \(names.count) frames: "
                     + "\(fit.passed ? "PASS" : "FAIL") (the mark: mean ≤ \(f(passMean, 0)), worst ≤ \(f(passWorst, 0)))")
        lines.append("In-sample mean ΔE \(f(fit.inSampleMeanDeltaE, 0)) (the fit on every frame, on those frames; not the check)")
        func matrix(_ m: [Double]) -> String { stride(from: 0, to: 9, by: 3).map { r in (r..<r + 3).map { String(format: "%.4f", m[$0]) }.joined(separator: " ") }.joined(separator: " | ") }
        lines.append("S (fit on every frame): \(matrix(fit.sensitivity))")
        lines.append("C (fit on every frame): \(matrix(fit.dye))")
        return lines
    }
}
#endif
