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
