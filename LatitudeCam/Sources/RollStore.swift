//
//  RollStore.swift
//  LatitudeCam
//
//  Keeps the loaded roll and the shelf of finished ones in UserDefaults, and
//  answers whether a stock can be pushed as far as the sensor allows.
//

import Foundation

final class RollStore: ObservableObject {
    @Published private(set) var current: Roll?
    @Published private(set) var history: [Roll]     // newest first

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        // A value that fails to decode (or fails Roll's own validation) is
        // treated as absent rather than crashing the launch.
        current = defaults.data(forKey: Pref.currentRoll)
            .flatMap { try? JSONDecoder().decode(Roll.self, from: $0) }
        history = defaults.data(forKey: Pref.rollHistory)
            .flatMap { try? JSONDecoder().decode([Lossy<Roll>].self, from: $0) }?
            .compactMap(\.value) ?? []
    }

    /// Loads a roll into the camera. Refuses while another roll is loaded.
    @discardableResult
    func load(_ roll: Roll) -> Bool {
        guard current == nil else { return false }
        current = roll
        persist()
        return true
    }

    /// Changes the loaded roll and saves at once. No-op without a roll.
    func update(_ change: (inout Roll) -> Void) {
        guard var roll = current else { return }
        change(&roll)
        current = roll
        persist()
    }

    /// Takes the roll out: kept in history if any frame was shot, else dropped.
    func rewind() {
        guard let roll = current else { return }
        if roll.shot > 0 { history.insert(roll, at: 0) }
        current = nil
        persist()
    }

    static func isAvailable(stock: FilmPreset, push: Int, isoRange: ClosedRange<Float>) -> Bool {
        isoRange.contains(Float(Roll.iso(box: stock.boxISO, push: push)))
    }

    /// Decodes to nil instead of throwing, so one invalid stored roll is
    /// dropped without taking the rest of the shelf with it.
    private struct Lossy<T: Decodable>: Decodable {
        let value: T?
        init(from decoder: Decoder) throws {
            value = try? decoder.singleValueContainer().decode(T.self)
        }
    }

    private func persist() {
        if let current, let data = try? JSONEncoder().encode(current) {
            defaults.set(data, forKey: Pref.currentRoll)
        } else {
            defaults.removeObject(forKey: Pref.currentRoll)
        }
        if let data = try? JSONEncoder().encode(history) {
            defaults.set(data, forKey: Pref.rollHistory)
        }
    }
}
