import LatitudeKit
import SwiftUI

/// The film at the camera: the stocks by family with their character lines and a tick on the roll's film, and at the bottom the
/// 12 / 48 MP switch. Picking a film loads it (see `CaptureModel.load`) and closes the sheet; picking the ticked film just closes it.
struct FilmSheet: View {
    /// The roll's film, ticked.
    let chosen: String
    /// Nil in a roll's mode: no 12 / 48 MP switch.
    let abilities: StillAbilities?
    let capture: CaptureModel?
    /// The question asked before a pick applies; a nil question applies it at once.
    let confirmation: (FilmStock) -> String?
    let pick: (FilmStock) async throws -> Void
    let onClose: () -> Void
    @State private var failure: String?
    @State private var pending: FilmStock?

    /// At the camera: a pick loads the film for the next frames.
    init(capture: CaptureModel, abilities: StillAbilities, onClose: @escaping () -> Void) {
        self.capture = capture; self.abilities = abilities; self.onClose = onClose
        chosen = capture.roll?.stockID ?? CaptureModel.firstStock
        confirmation = { Self.cameraQuestion($0, frame: capture.frame) }
        pick = { try await capture.load($0) }
    }

    /// At a roll: a pick asks `confirmation`, then changes every frame.
    init(rollFilm: String, confirmation: @escaping (FilmStock) -> String?, pick: @escaping (FilmStock) async throws -> Void,
         onClose: @escaping () -> Void) {
        capture = nil; abilities = nil; chosen = rollFilm; self.confirmation = confirmation; self.pick = pick; self.onClose = onClose
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Film").font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Done", action: onClose).frame(minWidth: 44, minHeight: 44).tint(.amberText)
            }
            .padding(.horizontal, 20).padding(.top, 8)
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        ForEach(FilmFamily.allCases, id: \.self) { family in
                            VStack(alignment: .leading, spacing: 8) {
                                Text(family.rawValue.uppercased()).galleryLabel().padding(.horizontal, 4)
                                FilmGroup {
                                    ForEach(FilmStock.all.filter { $0.family == family }) { row($0, on: $0.id == chosen).id($0.id) }
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 20).padding(.vertical, 16)
                }
                .scrollIndicators(.hidden)
                .onAppear { proxy.scrollTo(chosen, anchor: .center) }     // the ticked film is in view, even far down the list
            }
            if let capture, let abilities { sizeSwitch(capture, abilities).padding(.horizontal, 20).padding(.bottom, 16).padding(.top, 8) }
        }
        .foregroundStyle(ControlStyle.text)
        .presentationBackground(GalleryStyle.background)
        .presentationDetents([.large])
        .confirmationDialog(pending.flatMap(confirmation) ?? "", isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
                            titleVisibility: .visible) {
            Button(capture == nil ? "Change film" : "Start new roll") { if let stock = pending { choose(stock) } }
            Button("Cancel", role: .cancel) {}
        }
        #if DEBUG
        .task { if let id = ProcessInfo.processInfo.environment["LAT2_CONFIRM_STOCK"], capture == nil { pending = FilmStock.stock(id: id) } }
        #endif
        .alert(failure ?? "", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {}
    }

    private func choose(_ stock: FilmStock) {
        Task {
            do { try await pick(stock); onClose() }
            catch { failure = capture == nil ? "The film could not be changed. Try again." : ScreenText.filmNotLoaded }
        }
    }

    /// At the camera, a roll with frames ends when another film is loaded: asked first. An empty roll just changes.
    static func cameraQuestion(_ stock: FilmStock, frame: Int) -> String? {
        frame > 0 ? "Start a new roll on \(stock.name)? This roll keeps its film." : nil
    }

    private func row(_ stock: FilmStock, on: Bool) -> some View {
        Button {
            if on { onClose() } else if confirmation(stock) != nil { pending = stock } else { choose(stock) }
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(stock.name).font(.body.weight(on ? .semibold : .regular))
                    Text(stock.character).font(.footnote).foregroundStyle(GalleryStyle.quietColour)
                }
                Spacer(minLength: 8)
                if on { Image(systemName: "checkmark").font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.amberText) }
            }
            .frame(minHeight: 56)
            // The loaded film: a 2 pt amber edge as well as the check, so it is not told by colour alone.
            .padding(.horizontal, 12)
            .overlay { if on { RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.amber, lineWidth: 2).padding(.vertical, 4) } }
            .padding(.horizontal, -12)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(stock.name), \(stock.character)")
        .accessibilityValue(on ? "chosen" : "")
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }

    private func sizeSwitch(_ capture: CaptureModel, _ abilities: StillAbilities) -> some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                sizeKey(capture, "12 MP", .sensor12, enabled: true)
                sizeKey(capture, "48 MP", .proRAW48, enabled: abilities.proRAW)
            }
            .padding(4)
            .instrumentGlass(in: .capsule)
            if !abilities.proRAW {
                Text(ScreenText.needsProRAWSentence).font(.footnote).foregroundStyle(GalleryStyle.quietColour).multilineTextAlignment(.center)
            }
        }
    }

    private func sizeKey(_ capture: CaptureModel, _ name: String, _ size: StillSize, enabled: Bool) -> some View {
        let on = capture.size == size
        return Button { capture.size = size } label: {
            Text(name).font(.system(size: 15, weight: .semibold))
                .foregroundStyle(on ? SettingsStyle.onAmber : ControlStyle.text.opacity(enabled ? 1 : 0.35))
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

/// A plate of rows with hairlines between them, as the settings screen's groups are.
private struct FilmGroup<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Group(subviews: content) { rows in
                ForEach(rows) { row in
                    if row.id != rows.first?.id { Rectangle().fill(ControlStyle.hairline).frame(height: 1) }
                    row
                }
            }
        }
        .padding(.horizontal, 16)
        .plate(.rect(cornerRadius: 22))
    }
}
