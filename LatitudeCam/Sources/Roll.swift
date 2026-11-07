//
//  Roll.swift
//  LatitudeCam
//
//  One loaded roll of film: a stock, a fixed length, an optional push, and a
//  crank that must be wound between exposures. Pure value type, no UI.
//

import Foundation

struct Roll: Codable, Equatable, Identifiable {
    let id: UUID
    let stockID: String
    let length: Int
    let push: Int
    let startedAt: Date
    private(set) var shot: Int
    private(set) var cocked: Bool
    private(set) var assetIDs: [String]

    static let lengths = [12, 24, 36]
    static let defaultLength = 12
    static let pushes = [-1, 0, 1, 2]

    init?(stock: FilmPreset, length: Int = Roll.defaultLength, push: Int = 0, now: Date = Date()) {
        guard Roll.lengths.contains(length), Roll.pushes.contains(push) else { return nil }
        self.id = UUID()
        self.stockID = stock.id
        self.length = length
        self.push = push
        self.startedAt = now
        self.shot = 0
        self.cocked = true
        self.assetIDs = []
    }

    private enum CodingKeys: String, CodingKey {
        case id, stockID, length, push, startedAt, shot, cocked, assetIDs
    }

    /// Decoding re-checks what `init?` guarantees, so a hand-edited or stale
    /// stored roll can never load in a state the camera could not have made.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        stockID = try c.decode(String.self, forKey: .stockID)
        length = try c.decode(Int.self, forKey: .length)
        push = try c.decode(Int.self, forKey: .push)
        startedAt = try c.decode(Date.self, forKey: .startedAt)
        shot = try c.decode(Int.self, forKey: .shot)
        cocked = try c.decode(Bool.self, forKey: .cocked)
        assetIDs = try c.decode([String].self, forKey: .assetIDs)
        guard Roll.lengths.contains(length),
              Roll.pushes.contains(push),
              0...length ~= shot,
              assetIDs.count <= shot,
              !(shot >= length && cocked),
              FilmPreset.all.contains(where: { $0.id == stockID })
        else {
            throw DecodingError.dataCorrupted(.init(
                codingPath: decoder.codingPath,
                debugDescription: "Stored roll is inconsistent"))
        }
    }

    var stock: FilmPreset {
        FilmPreset.all.first { $0.id == stockID } ?? FilmPreset.all[0]
    }

    static func iso(box: Int, push: Int) -> Int {
        Int((Double(box) * pow(2, Double(push))).rounded())
    }

    var iso: Int { Roll.iso(box: stock.boxISO, push: push) }
    var isFinished: Bool { shot >= length }
    var nextFrame: Int { min(shot + 1, length) }

    @discardableResult
    mutating func fire() -> Bool {
        guard cocked, !isFinished else { return false }
        shot += 1
        cocked = false
        return true
    }

    @discardableResult
    mutating func wind() -> Bool {
        guard !cocked, !isFinished else { return false }
        cocked = true
        return true
    }

    mutating func record(assetID: String) {
        assetIDs.append(assetID)
    }
}
