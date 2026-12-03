import LatitudeKit
import SwiftUI

/// The film at the camera: the stocks by family with their character lines and a tick on the roll's film, and at the bottom the
/// 12 / 48 MP switch. Picking a film loads it (see `CaptureModel.load`) and closes the sheet.
struct FilmSheet: View {
    let capture: CaptureModel
    let abilities: StillAbilities
    let onClose: () -> Void
    @State private var failure: String?

    var body: some View {
        let chosen = capture.roll?.stockID ?? CaptureModel.firstStock
        VStack(spacing: 0) {
            HStack {
                Text("Film").font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Done", action: onClose).frame(minWidth: 44, minHeight: 44).tint(.amber)
            }
            .padding(.horizontal, 20).padding(.top, 8)
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    ForEach(FilmFamily.allCases, id: \.self) { family in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(family.rawValue.uppercased()).galleryLabel().padding(.horizontal, 4)
                            FilmGroup {
                                ForEach(FilmStock.all.filter { $0.family == family }) { row($0, on: $0.id == chosen) }
                            }
                        }
                    }
                }
                .padding(.horizontal, 20).padding(.vertical, 16)
            }
            .scrollIndicators(.hidden)
            sizeSwitch.padding(.horizontal, 20).padding(.bottom, 16).padding(.top, 8)
        }
        .foregroundStyle(.white)
        .presentationBackground(GalleryStyle.background)
        .presentationDetents([.large])
        .preferredColorScheme(.dark)
        .alert(failure ?? "", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {}
    }

    private func row(_ stock: FilmStock, on: Bool) -> some View {
        Button {
            Task {
                do { try await capture.load(stock); onClose() }
                catch { failure = CaptureModel.notKept }
            }
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(stock.name).font(.body.weight(on ? .semibold : .regular))
                    Text(stock.character).font(.footnote).foregroundStyle(GalleryStyle.quietColour)
                }
                Spacer(minLength: 8)
                if on { Image(systemName: "checkmark").font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.amber) }
            }
            .frame(minHeight: 56)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(stock.name), \(stock.character)")
        .accessibilityValue(on ? "chosen" : "")
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }

    private var sizeSwitch: some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                sizeKey("12 MP", .sensor12, enabled: true)
                sizeKey("48 MP", .proRAW48, enabled: abilities.proRAW)
            }
            .padding(4)
            .glassEffect(.instrument, in: .capsule)
            if !abilities.proRAW {
                Text(ScreenText.needsProRAWSentence).font(.footnote).foregroundStyle(GalleryStyle.quietColour).multilineTextAlignment(.center)
            }
        }
    }

    private func sizeKey(_ name: String, _ size: StillSize, enabled: Bool) -> some View {
        let on = capture.size == size
        return Button { capture.size = size } label: {
            Text(name).font(.system(size: 15, weight: .semibold))
                .foregroundStyle(on ? SettingsStyle.onAmber : .white.opacity(enabled ? 1 : 0.35))
                .frame(maxWidth: .infinity, minHeight: 44)
                .background { if on { SettingsStyle.lit(.capsule) } }
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(name)
        .accessibilityHint(enabled ? "" : ScreenText.needsProRAWSentence)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// A glass panel of rows with hairlines between them, as the settings screen's groups are.
private struct FilmGroup<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Group(subviews: content) { rows in
                ForEach(rows) { row in
                    if row.id != rows.first?.id { Rectangle().fill(.white.opacity(0.09)).frame(height: 1) }
                    row
                }
            }
        }
        .padding(.horizontal, 16)
        .glassEffect(.instrument, in: .rect(cornerRadius: 22))
    }
}
