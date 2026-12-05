import LatitudeKit
import SwiftUI

/// A frame's layers as a stack: what is kept, what it weighs, which can go, and which one the frame develops from.
struct NegativeSheet: View {
    struct Plate: Identifiable, Equatable {
        let layer: Layer?              // nil is the recipe plate
        let title: String
        let bytes: Int64?
        let note: String?
        let canSwitchOff: Bool
        let present: Bool
        var id: String { layer?.rawValue ?? "recipe" }
    }

    static let deleteMessage = "This frame keeps its other layers. This can't be undone."
    static func deleteTitle(_ p: Plate) -> String { "Delete the \(p.title)?" }
    static let processedLine = "Processed negative: the camera's own photo, with less room to change."

    static func name(_ s: Source) -> String {
        switch s { case .sensorRAW: "Sensor RAW"; case .proRAW: "ProRAW"; case .processed: "Camera photo" }
    }

    static func summary(layers: Int, bytes: Int64) -> String {
        "\(layers) layers · about \(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file))"
    }

    static func plates(for n: Negative, bytes: [Layer: Int64]) -> [Plate] {
        let images: [Layer] = [.proRAW, .sensorRAW, .processed].filter(n.layers.contains)
        func image(_ layer: Layer, _ title: String) -> Plate {
            let here = n.layers.contains(layer)
            let last = here && images.count == 1
            return Plate(layer: layer, title: title, bytes: here ? bytes[layer] : nil,
                         note: here ? (last ? "A frame keeps at least one layer." : nil) : "Not recorded for this frame.",
                         canSwitchOff: here && !last, present: here)
        }
        let unrecorded = "Latitude doesn't record this yet."
        var plates = [Plate(layer: nil, title: "Recipe · the look, as text", bytes: nil, note: nil, canSwitchOff: false, present: true),
                      Plate(layer: .gainMap, title: "HDR gain map", bytes: nil, note: unrecorded, canSwitchOff: false, present: false),
                      Plate(layer: .depth, title: "Depth", bytes: nil, note: unrecorded, canSwitchOff: false, present: false),
                      image(.proRAW, "ProRAW 48 MP · merged by Apple"),
                      image(.sensorRAW, "Sensor RAW 12 MP · untouched")]
        if n.layers.contains(.processed) { plates.append(image(.processed, "Camera photo · processed by Apple")) }
        return plates
    }

    let model: GalleryModel, id: UUID
    @State private var loaded: [Layer: Int64]?     // nil until the sizes are read
    @State private var doomed: Plate?
    @State private var failure: String?
    @Environment(\.dismiss) private var dismiss

    private var negative: Negative? { model.rolls.lazy.flatMap(\.frames).first { $0.id == id } }

    var body: some View {
        NavigationStack {
            if let n = negative {
                let bytes = loaded ?? [:]
                let plates = Self.plates(for: n, bytes: bytes)
                let present = plates.filter(\.present)
                let chosen = Source.chosen(for: n)
                List {
                    Section {
                        if loaded != nil { Text(Self.summary(layers: present.count, bytes: bytes.values.reduce(0, +))).foregroundStyle(.secondary) }
                        if n.processed { Text(Self.processedLine).foregroundStyle(.secondary) }
                    }
                    .listRowBackground(ControlStyle.plate)
                    Section {
                        Menu {
                            ForEach([Source.sensorRAW, .proRAW, .processed].filter { n.layers.contains($0.layer) }, id: \.self) { s in
                                Button(Self.name(s)) { develop(s) }
                            }
                        } label: {
                            HStack { Text("Develop from").foregroundStyle(ControlStyle.text); Spacer(); Text(Self.name(chosen)).foregroundStyle(Color.amberText) }
                        }
                    }
                    .listRowBackground(ControlStyle.plate)
                    Section {
                        ForEach(plates) { p in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(p.title).foregroundStyle(p.present ? .primary : .secondary)
                                    if let note = p.note { Text(note).font(.footnote).foregroundStyle(.secondary) }
                                }
                                Spacer()
                                if loaded != nil, let b = p.bytes { Text(ByteCountFormatter.string(fromByteCount: b, countStyle: .file)).foregroundStyle(.secondary) }
                                // A kept layer is on; switching it off asks first. A layer that can't go, or isn't there, is a disabled toggle.
                                Toggle(p.title, isOn: Binding(get: { p.present && doomed?.id != p.id },
                                                              set: { if !$0, p.canSwitchOff { doomed = p } }))
                                    .labelsHidden().tint(.amber).disabled(!p.canSwitchOff)
                            }
                            .listRowBackground(ControlStyle.plate)
                        }
                    }
                }
                .scrollContentBackground(.hidden)              // the sheet's own glass shows behind the plates
                .navigationTitle("The negative").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
                .confirmationDialog(doomed.map(Self.deleteTitle) ?? "", isPresented: Binding(get: { doomed != nil }, set: { if !$0 { doomed = nil } }),
                                    titleVisibility: .visible) {
                    Button("Delete", role: .destructive) { if let l = doomed?.layer { remove(l) } }
                } message: { Text(Self.deleteMessage) }
                .alert(failure ?? "", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
                    Button("OK", role: .cancel) {}
                }
                .task(id: n.layers) { loaded = await model.layerBytes(of: id) }
            }
        }
    }

    private func develop(_ s: Source) {
        Task { do { try await model.developFrom(s, for: id) } catch { failure = "The frame could not be changed." } }
    }

    private func remove(_ l: Layer) {
        Task { do { try await model.deleteLayer(l, of: id) } catch { failure = "The layer could not be deleted." } }
    }
}
