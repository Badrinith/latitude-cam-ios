import Foundation
import LatitudeKit

let usage = "Usage: latitude-develop <in.dng> <out.heic|out.jpg> [--exposure <stops>] [--grain <0-1>] [--proraw]"

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

func sentence(_ error: Error) -> String {
    switch error {
    case RawError.unreadable: "The file is not a readable RAW file."
    case RawError.outOfBounds: "The picture is too large to develop."
    case StoreError.cannotWrite: "The temporary negative store could not be written."
    case is StoreError: "The negative could not be stored."
    case ExportError.noScratchSpace: "There is not enough memory or disk space to export this picture."
    case ExportError.couldNotWrite: "The output file could not be written."
    case GPUError.noMetal: "This Mac has no usable Metal graphics."
    case GPUError.outOfMemory: "The graphics memory ran out."
    default: "Could not develop the file: \(error.localizedDescription)"
    }
}

var positional: [String] = [], exposure: Double?, grain: Double?, proRAW = false
var args = CommandLine.arguments.dropFirst()
while let arg = args.popFirst() {
    switch arg {
    case "--proraw": proRAW = true
    case "--exposure", "--grain":
        guard let text = args.popFirst(), let value = Double(text), value.isFinite else { fail("\(arg) needs a number. \(usage)") }
        if arg == "--exposure" { exposure = value } else { grain = value }
    default:
        if arg.hasPrefix("--") { fail("Unknown option \(arg). \(usage)") }
        positional.append(arg)
    }
}
guard positional.count == 2 else { fail(usage) }
if let exposure, !(-3...3).contains(exposure) { fail("--exposure must be between -3 and 3 stops.") }
if let grain, !(0...1).contains(grain) { fail("--grain must be between 0 and 1.") }

let input = URL(fileURLWithPath: positional[0]), output = URL(fileURLWithPath: positional[1])
let format: ExportFormat
switch output.pathExtension.lowercased() {
case "heic", "heif": format = .heif10
case "jpg", "jpeg": format = .jpeg
default: fail("The output file must end in .heic, .heif, .jpg or .jpeg.")
}
guard FileManager.default.isReadableFile(atPath: input.path) else { fail("The input file cannot be opened.") }

let storeFolder = FileManager.default.temporaryDirectory.appendingPathComponent("latitude-develop-\(UUID().uuidString)")
defer { try? FileManager.default.removeItem(at: storeFolder) }   // exit() skips this, so the catch below removes the folder first

do {
    var recipe = Recipe.neutral
    if let exposure { recipe.exposure = exposure }
    if let grain { recipe.film.grain = grain }
    let layer: Layer = proRAW ? .proRAW : .sensorRAW
    let negative = Negative(id: UUID(), rollID: UUID(), shotAt: Date(), recipe: recipe, layers: [layer], processed: false, photosAssetID: nil)
    let gpu = try GPU.shared()
    let store = try NegativeStore(root: storeFolder)
    try await store.add(negative, files: [layer: input])
    let exporter = Exporter(developer: try Developer(gpu: gpu, store: store), gpu: gpu)
    let start = Date()
    let size = try await exporter.export(negative.id, source: proRAW ? .proRAW : .sensorRAW, format: format, to: output)
    print("\(Int(size.width)) x \(Int(size.height)) pixels in \(String(format: "%.2f", Date().timeIntervalSince(start))) seconds")
} catch {
    try? FileManager.default.removeItem(at: storeFolder)
    fail(sentence(error))
}
