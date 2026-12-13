#if os(macOS)
import Foundation
import LatitudeKit

let usage = """
Usage: latitude-film --stock <id> --curves <entry.json> --base x,y,w,h <tiff>… [--corners x1,y1,…,x4,y4] [--bracket -1,0,1]
                     [--models <FilmModels.json>] [--assume-linear] [--dry-run]
  --stock          the film stock the scans model (an id such as petal-160)
  --curves         the stock's realName, dataSheet and curves { r, g, b: [[logH, D], …] }, as read off the data sheet
  --base           the rebate (clear, unexposed film) in pixels, y down; once for every frame, or once per frame in order
  --corners        the chart's four outer corners, clockwise from top-left, in pixels; skips detection; once, or once per frame
  --bracket        each frame's exposure as shot, in stops, in order; where the fit starts (default 0 for every frame)
  --models         the model list to update (default: Packages/LatitudeKit/Sources/LatitudeKit/FilmModels.json)
  --assume-linear  read a TIFF with no embedded colour profile as linear light in Display P3 primaries
  --dry-run        print the report and write the overlays, but leave the model list alone
Give 3 or more flat 16-bit TIFF scans of the chart (−1, 0 and +1 stops); each is decoded through its colour profile to linear
Display P3, the space the app renders in, and the fit and its ΔE are taken there. The entry is written passed or not; `cleared` is never set.
\(ChartTool.checkOverlays)
"""

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

func numbers(_ text: String?, _ count: Int?, _ option: String) -> [Double] {
    let values = (text ?? "").split(separator: ",").map { Double($0) }
    guard !values.isEmpty, values.allSatisfy({ $0?.isFinite == true }), count == nil || values.count == count
    else { fail("\(option) needs \(count.map { "\($0)" } ?? "comma-separated") numbers.\n\(usage)") }
    return values.compactMap { $0 }
}

var files: [URL] = [], stock: String?, curves: URL?, bases: [CGRect] = [], corners: [[CGPoint]] = [], bracket: [Double]?
var models: URL?, assumeLinear = false, dryRun = false
var args = CommandLine.arguments.dropFirst()
while let arg = args.popFirst() {
    switch arg {
    case "--dry-run": dryRun = true
    case "--assume-linear": assumeLinear = true
    case "--stock":
        guard let id = args.popFirst() else { fail("--stock needs an id.\n\(usage)") }
        stock = id
    case "--curves":
        guard let path = args.popFirst() else { fail("--curves needs a path.\n\(usage)") }
        curves = URL(fileURLWithPath: path)
    case "--models":
        guard let path = args.popFirst() else { fail("--models needs a path.\n\(usage)") }
        models = URL(fileURLWithPath: path)
    case "--base":
        let n = numbers(args.popFirst(), 4, "--base")
        bases.append(CGRect(x: n[0], y: n[1], width: n[2], height: n[3]))
    case "--corners":
        let n = numbers(args.popFirst(), 8, "--corners")
        corners.append(stride(from: 0, to: 8, by: 2).map { CGPoint(x: n[$0], y: n[$0 + 1]) })
    case "--bracket": bracket = numbers(args.popFirst(), nil, "--bracket")
    default:
        if arg.hasPrefix("--") { fail("Unknown option \(arg).\n\(usage)") }
        files.append(URL(fileURLWithPath: arg))
    }
}
guard !files.isEmpty, let stock, let curves, !bases.isEmpty else { fail(usage) }
for file in files + [curves] where !FileManager.default.isReadableFile(atPath: file.path) { fail("\(file.path) cannot be opened.") }

// From the repository root, or from Packages/LatitudeKit.
let candidates = ["Packages/LatitudeKit/Sources/LatitudeKit/FilmModels.json", "Sources/LatitudeKit/FilmModels.json"]
guard let target = models ?? candidates.map({ URL(fileURLWithPath: $0) }).first(where: { FileManager.default.fileExists(atPath: $0.path) })
else { fail("Cannot find FilmModels.json; run from the repository root or pass --models.") }

do {
    try FilmFit.run(files, stock: stock, curves: curves, base: bases, corners: corners.isEmpty ? nil : corners, bracket: bracket,
                    models: target, assumeLinear: assumeLinear, dryRun: dryRun)
} catch {
    fail(error.localizedDescription)
}
#endif
