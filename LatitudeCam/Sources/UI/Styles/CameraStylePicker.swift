//
//  CameraStylePicker.swift
//  LatitudeCam
//
//  Settings list of the ten camera styles, each with a live, non-interactive
//  preview of its Waist Level panel.
//

import SwiftUI

struct CameraStylePicker: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(Pref.cameraStyle) private var styleID = CameraStyleID.thumbArc.rawValue
    @AppStorage(Pref.viewfinderControls) private var controls = "Top Plate"

    static let previewSuite = "style-preview"
    private static let tile = CGSize(width: 120, height: 160)
    private static let panel = CGSize(width: 402, height: 380)   // the 17 Pro panel

    /// Previews write to their own suite so a tap-through never advances the real roll.
    @MainActor static func makePreviewModel() -> WaistLevelModel {
        WaistLevelModel(rolls: RollStore(defaults: UserDefaults(suiteName: previewSuite)!))
    }

    @StateObject private var model = CameraStylePicker.makePreviewModel()
    @State private var readout = ExposureReadout()

    var body: some View {
        ZStack {
            Ink.base.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ScreenHeader(title: "Camera Style", leading: AnyView(back)) { EmptyView() }
                        .padding(.bottom, 20)
                    LazyVStack(spacing: 0) {
                        ForEach(Array(CameraStyle.all.enumerated()), id: \.element.id) { i, style in
                            row(style, isLast: i == CameraStyle.all.count - 1)
                        }
                    }
                    .background(Ink.card, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 32)
            }
        }
        .presentationBackground(Ink.base)
    }

    private var back: some View {
        Button { Haptics.tap(); dismiss() } label: {
            Image(systemName: "chevron.left")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Accent.amber)
                .frame(width: 44, height: 44, alignment: .leading)
        }
        .accessibilityLabel("Back")
    }

    private func row(_ style: CameraStyle, isLast: Bool) -> some View {
        let selected = style.id.rawValue == styleID
        let scale = min(Self.tile.width / Self.panel.width, Self.tile.height / Self.panel.height)
        return Button {
            styleID = style.id.rawValue
            controls = "Waist Level"   // a style only shows on the Waist Level screen
            Haptics.detent()
            dismiss()
        } label: {
            HStack(spacing: 14) {
                StylePanel(style: style, model: model, readout: readout, size: Self.panel,
                           interactive: false, capture: { false })
                    .environment(\.stylePreview, true)
                    .scaleEffect(scale)
                    .frame(width: Self.tile.width, height: Self.tile.height)
                    .background(style.materials.body)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                VStack(alignment: .leading, spacing: 4) {
                    Text(style.name).font(.ui(17)).foregroundStyle(Tone.primary)
                    Text(style.line).font(.ui(13)).foregroundStyle(Tone.secondary)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 8)
                if selected {
                    Image(systemName: "checkmark").font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Accent.amber)
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .overlay(alignment: .bottom) {
                if !isLast { Rectangle().fill(Tone.separator).frame(height: 0.5).padding(.leading, 18) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(style.name), \(style.line)")
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}
