import ImageIO
import LatitudeKit
import SwiftUI

/// The card of the photograph shown, over its foot while it is out: it slides in once the file is read, and away again.
struct PhotoInfo: View {
    let negative: Negative?, isOut: Bool, model: GalleryModel
    /// Nil over the camera, where a slide on the card winds the film like one beside it.
    var putAway: (() -> Void)?, openPhotos: (() -> Void)?
    @State private var read: (key: [String], exposure: CaptureMetadata?, file: InfoCard.Fact?)?
    @State private var reading: MeterReading?   // the frame's own meter reading, which takes longer
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let key = isOut ? negative.map { [$0.id.uuidString, Source.chosen(for: $0).layer.rawValue] } : nil
        ZStack(alignment: .bottom) {
            if let negative, let read, read.key == key {
                InfoCard(negative: negative, exposure: read.exposure, file: read.file, reading: reading, inPhotos: openPhotos != nil && model.inPhotos(negative)) { openPhotos?() }
                    .padding(12).transition(reduceMotion ? .opacity : .move(edge: openPhotos == nil ? .trailing : .bottom).combined(with: .opacity))
                    .gesture(PutsAway(action: putAway))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .allowsHitTesting(openPhotos != nil)
        .animation(Motion.of(Film.open, reduceMotion), value: key)
        .task(id: key) {
            reading = nil
            guard let key, let n = negative else { return }
            let url = await model.file(of: n)
            let found = await Task.detached { (url.flatMap { CaptureModel.metadata(of: $0, for: n) }, url.flatMap(InfoCard.file)) }.value
            guard !Task.isCancelled else { return }
            withAnimation(Motion.of(Film.open, reduceMotion)) { read = (key, found.0, found.1) }
            let metered = await model.reading(of: n.id)
            if !Task.isCancelled { withAnimation(Motion.of(Film.open, reduceMotion)) { reading = metered } }
        }
    }
}

/// How a photograph was taken, as a length of its own film laid over it: the film and date printed along the edge, the exposure in the
/// windows it was set with, and the camera, scene, file and place under them.
struct InfoCard: View {
    /// One thing the file or the record says. `name` is for VoiceOver; the icon says it to the eye.
    struct Fact: Equatable { let name: String, mark: Mark, value: String; var note = ""; var isOff = false }

    let negative: Negative, exposure: CaptureMetadata?, file: Fact?, reading: MeterReading?, inPhotos: Bool
    let openPhotos: () -> Void
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let windows = Self.windows(exposure, of: negative), facts = Self.facts(exposure, of: negative, reading: reading, file: file)
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 7) {
                RoundedRectangle(cornerRadius: 1.5).fill(Barrel.film(negative.recipe.film.stockID)).frame(width: 8, height: 12).accessibilityHidden(true)
                Text(FrameViewer.filmBadge(negative.recipe.film).uppercased())
                Spacer(minLength: 12)
                Text(FrameViewer.dateLine(exposure?.shotAt ?? negative.shotAt, timeZone: exposure?.timeZone ?? .current).uppercased())
            }
            .font(Barrel.din(13)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7).foregroundStyle(Film.print)
            .accessibilityElement(children: .combine)
            if !windows.isEmpty {
                HStack(spacing: 8) { ForEach(windows, id: \.name) { window($0) } }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 16, alignment: .topLeading), count: type.isAccessibilitySize ? 1 : 2), alignment: .leading, spacing: 14) {
                ForEach(facts, id: \.name) { row($0) }
            }
            if inPhotos {
                // iOS lets an app open Photos but not one photo in it, so the button does not promise the frame.
                Button(action: openPhotos) {
                    HStack(spacing: 9) { CameraMark(.photo, size: 18).foregroundStyle(ControlStyle.muted); Text("Open Photos"); Spacer(); CameraMark(.outside, size: 14).foregroundStyle(ControlStyle.muted) }
                        .font(.footnote.weight(.semibold)).foregroundStyle(ControlStyle.text).frame(minHeight: 44).contentShape(.rect)
                }
                .buttonStyle(PressStyle(click: .tick))
                .overlay(alignment: .top) { Color.white.opacity(0.1).frame(height: 1) }
            }
        }
        .padding(.horizontal, 14).padding(.top, 13).padding(.bottom, inPhotos ? 2 : 15)
        .frame(maxWidth: 420, alignment: .leading)
        .glassEffect(.regular.tint(Film.base.opacity(0.78)), in: .rect(cornerRadius: 18))
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .accessibilityElement(children: .contain)
    }

    /// A window in the film, as the camera's own (`Hole`), but only to read.
    private func window(_ f: Fact) -> some View {
        VStack(spacing: 5) {
            CameraMark(f.mark, size: 20)
            Text(f.value).font(Barrel.din(15)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.55).padding(.horizontal, 4)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity).frame(height: 58)
        .background(Film.hole, in: .rect(cornerRadius: 10))
        .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(LinearGradient(colors: [.white.opacity(contrast == .increased ? 1 : 0.26), .white.opacity(contrast == .increased ? 1 : 0.05)], startPoint: .top, endPoint: .bottom), lineWidth: 1) }
        .accessibilityElement(children: .ignore).accessibilityLabel(f.name).accessibilityValue(f.value)
    }
    private func row(_ f: Fact) -> some View {
        HStack(alignment: .top, spacing: 9) {
            CameraMark(f.mark, size: 18).foregroundStyle(ControlStyle.muted)
            VStack(alignment: .leading, spacing: 2) {
                Text(f.value).font(.footnote.weight(.semibold)).foregroundStyle(ControlStyle.text).lineLimit(type.isAccessibilitySize ? nil : 1).minimumScaleFactor(0.8)
                if !f.note.isEmpty { Text(f.note).font(.caption).foregroundStyle(f.isOff ? Color.accentText : ControlStyle.muted) }
            }
            .monospacedDigit().fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .ignore).accessibilityLabel(f.name).accessibilityValue([f.value, f.note].filter { !$0.isEmpty }.joined(separator: ", "))
    }

    // MARK: What it says

    /// The exposure, leaving out what neither the file nor the record says.
    static func windows(_ m: CaptureMetadata?, of n: Negative) -> [Fact] {
        var all: [Fact] = []
        if let s = m?.exposureSeconds, s > 0 {
            all.append(Fact(name: "Shutter", mark: .speed, value: s < 1 ? "1/\(Int((1 / s).rounded()))" : (s.rounded() == s ? "\(Int(s))s" : String(format: "%.1fs", s))))
        }
        if let f = m?.fNumber, f > 0 { all.append(Fact(name: "Aperture", mark: .iris, value: String(format: "ƒ%.1f", f))) }
        if let iso = m?.iso, iso > 0 { all.append(Fact(name: "ISO", mark: .grains, value: "\(Int(iso.rounded()))")) }
        if let ev = m?.numbers["ExposureBiasValue"], abs(ev) >= 0.05 { all.append(Fact(name: "Exposure compensation", mark: .light, value: String(format: "%+.1f", ev))) }
        if let k = n.white?.kelvin, k > 0 { all.append(Fact(name: "White balance", mark: .warmth, value: "\(Int((k / 100).rounded()) * 100)K")) }
        return all
    }
    static func facts(_ m: CaptureMetadata?, of n: Negative, reading: MeterReading?, file: Fact?) -> [Fact] {
        var all: [Fact] = []
        let model = m?.model ?? "", lens = lensName(m?.lensModel ?? "", model: model)
        let flash = m?.numbers["Flash"].map { Int($0) & 1 == 1 } == true ? "Flash fired" : ""
        let camera = [model, lens, flash].filter { !$0.isEmpty }
        if let first = camera.first { all.append(Fact(name: "Camera", mark: .camera, value: first, note: camera.dropFirst().joined(separator: ", "))) }
        if let file { all.append(file) }
        if reading != nil {
            let band = FrameViewer.band(reading: reading, film: n.recipe)
            if let verdict = band.verdict { all.append(Fact(name: "Scene", mark: .histogram, value: String(band.text.prefix { $0 != "," }), note: verdict == "Fits" ? "Fits the film" : verdict, isOff: verdict != "Fits")) }
        }
        if let p = n.place { all.append(Fact(name: "Location", mark: .pin, value: placeLine(p.latitude, "N", "S"), note: placeLine(p.longitude, "E", "W"))) }
        return all
    }
    /// "Back triple camera" of "iPhone 18 Pro Max back triple camera 6.765mm f/1.78": the phone and the aperture are said beside it. Another camera's lens keeps its name.
    static func lensName(_ lens: String, model: String) -> String {
        guard !model.isEmpty, lens.hasPrefix(model) else { return lens }
        let words = lens.dropFirst(model.count).split(separator: " ").prefix { $0.first?.isNumber != true }.joined(separator: " ")
        return words.prefix(1).uppercased() + words.dropFirst()
    }
    /// "12.97160° N"
    static func placeLine(_ degrees: Double, _ plus: String, _ minus: String) -> String { String(format: "%.5f° %@", abs(degrees), degrees < 0 ? minus : plus) }

    /// The file kept for the frame, as it was taken: "3024 × 4032", the way up it is seen, and "12 MP, 14.2 MB DNG". Nil when it cannot be read.
    nonisolated static func file(_ url: URL) -> Fact? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), let p = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = p[kCGImagePropertyPixelWidth] as? Int, let h = p[kCGImagePropertyPixelHeight] as? Int else { return nil }
        let turned = (5...8).contains(p[kCGImagePropertyOrientation] as? Int ?? 1), mp = Double(w * h) / 1e6
        let bytes = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).map { "\(ByteCountFormatter.string(fromByteCount: Int64($0), countStyle: .file)) " } ?? ""
        return Fact(name: "File", mark: .size, value: "\(turned ? h : w) × \(turned ? w : h)",
                    note: "\(mp < 1 ? String(format: "%.1f", mp) : "\(Int(mp.rounded()))") MP, \(bytes)\(url.pathExtension.uppercased())")
    }
}
