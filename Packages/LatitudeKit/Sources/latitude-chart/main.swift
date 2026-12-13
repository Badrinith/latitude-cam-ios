#if os(macOS)
import Foundation
import LatitudeKit

let usage = """
Usage: latitude-chart <dng>… --kind sensorRAW|proRAW [--corners x1,y1,x2,y2,x3,y3,x4,y4] [--profiles <CameraProfiles.json>] [--dry-run]
  --kind      which kind of RAW the files are (required)
  --corners   the chart's four outer corners, clockwise from top-left, in pixels of the decoded image; skips detection (one photo only)
  --profiles  the profile list to update (default: Packages/LatitudeKit/Sources/LatitudeKit/CameraProfiles.json)
  --dry-run   print the report and write the overlays, but leave the profile list alone
\(ChartTool.checkOverlays)
"""

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

var files: [URL] = [], kind: Source?, corners: [CGPoint]?, profiles: URL?, dryRun = false
var args = CommandLine.arguments.dropFirst()
while let arg = args.popFirst() {
    switch arg {
    case "--dry-run": dryRun = true
    case "--kind":
        guard let text = args.popFirst(), let value = Source(rawValue: text), value != .processed else { fail("--kind must be sensorRAW or proRAW.\n\(usage)") }
        kind = value
    case "--corners":
        let numbers = (args.popFirst() ?? "").split(separator: ",").compactMap { Double($0) }
        guard numbers.count == 8, numbers.allSatisfy(\.isFinite) else { fail("--corners needs eight numbers: x1,y1,x2,y2,x3,y3,x4,y4.\n\(usage)") }
        corners = stride(from: 0, to: 8, by: 2).map { CGPoint(x: numbers[$0], y: numbers[$0 + 1]) }
    case "--profiles":
        guard let path = args.popFirst() else { fail("--profiles needs a path.\n\(usage)") }
        profiles = URL(fileURLWithPath: path)
    default:
        if arg.hasPrefix("--") { fail("Unknown option \(arg).\n\(usage)") }
        files.append(URL(fileURLWithPath: arg))
    }
}
guard !files.isEmpty, let chosenKind = kind else { fail(usage) }
for file in files where !FileManager.default.isReadableFile(atPath: file.path) { fail("\(file.path) cannot be opened.") }

// From the repository root, or from Packages/LatitudeKit.
let candidates = ["Packages/LatitudeKit/Sources/LatitudeKit/CameraProfiles.json", "Sources/LatitudeKit/CameraProfiles.json"]
guard let target = profiles ?? candidates.map({ URL(fileURLWithPath: $0) }).first(where: { FileManager.default.fileExists(atPath: $0.path) })
else { fail("Cannot find CameraProfiles.json; run from the repository root or pass --profiles.") }

do {
    try ChartTool.run(files, kind: chosenKind, corners: corners, profiles: target, dryRun: dryRun)
} catch {
    fail(error.localizedDescription)
}
#endif
