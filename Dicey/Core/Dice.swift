//
//  Dice.swift
//  Dicey
//
//  Dice and the rules applied to them. Quick rolls and mechanic pools share
//  these types, and both the calculator and the roller read the same rules,
//  so the odds always describe the real rolls.
//

import Foundation

/// A kind of die: numbered 1…sides, Fudge/Fate (−1, 0, +1), or any list of faces.
nonisolated enum DieKind: Hashable, Codable, Comparable, Sendable {
    case standard(Int)
    case fudge
    /// Faces in any order and with repeats, e.g. [0, 0, 1, 1, 2, 3].
    case custom([Int])

    /// The dice offered in the tray. Any other size can be added as a custom die.
    static let tray: [DieKind] = [4, 6, 8, 10, 12, 20, 100].map { .standard($0) } + [.fudge]
    static let sidesRange = 2...1000

    /// Every face, with repeats; each is equally likely.
    var faces: [Int] {
        switch self {
        case .standard(let sides): sides >= 1 ? Array(1...sides) : []
        case .fudge: [-1, 0, 1]
        case .custom(let faces): faces
        }
    }

    /// Short enough to fit on a die glyph.
    var shortLabel: String {
        if case .custom(let faces) = self { return "d\(faces.count)*" }
        return label
    }

    var lowestFace: Int { faces.min() ?? 0 }
    var highestFace: Int { faces.max() ?? 0 }

    var label: String {
        switch self {
        case .standard(let sides): "d\(sides)"
        case .fudge: "dF"
        case .custom(let faces): "d{\(faces.map(String.init).joined(separator: ","))}"
        }
    }

    /// Exploding needs more than one distinct face, or every roll would chain.
    var canExplode: Bool { self != .fudge && lowestFace < highestFace }

    static func < (lhs: DieKind, rhs: DieKind) -> Bool {
        switch (lhs, rhs) {
        case let (.standard(a), .standard(b)): a < b
        case let (.custom(a), .custom(b)): a.lexicographicallyPrecedes(b)
        case (.standard, _): true
        case (.fudge, .custom): true
        default: false
        }
    }
}

nonisolated struct DiceGroup: Hashable, Sendable {
    var kind: DieKind
    var count: Int
    /// In a mechanic, the count can come from a param instead, e.g. `(skill)d6`.
    var countParam: String? = nil
}

nonisolated extension [DiceGroup] {
    var diceCount: Int { reduce(0) { $0 + $1.count } }

    /// Adds one die, merging it into a fixed-count group of the same kind.
    mutating func add(_ kind: DieKind) {
        guard diceCount < Mechanic.maxDice else { return }
        if let i = firstIndex(where: { $0.kind == kind && $0.countParam == nil }) {
            self[i].count += 1
        } else {
            append(DiceGroup(kind: kind, count: 1))
            sort { $0.kind < $1.kind }
        }
    }

    /// Takes one die out of group `i`, dropping the group when it was the last
    /// die (or a param-sized group). Named apart from `Array.remove(at:)`: with
    /// the same name, the inner call resolved to this method and recursed forever.
    mutating func removeDie(at i: Int) {
        guard indices.contains(i) else { return }
        if self[i].countParam == nil && self[i].count > 1 { self[i].count -= 1 } else { remove(at: i) }
    }
}

nonisolated enum KeepMode: String, CaseIterable, Sendable {
    case all = "All", highest = "Highest", lowest = "Lowest"
    case dropLowest = "Drop lowest", dropHighest = "Drop highest"
}

nonisolated enum RerollMode: String, CaseIterable, Sendable {
    case off = "Off", once = "Once", always = "Until higher"
}

nonisolated enum ExplodeMode: String, CaseIterable, Sendable {
    case off = "Off", onMax = "On max", atLeast = "On or above"
}

nonisolated enum Comparison: String, CaseIterable, Sendable {
    case atLeast = ">=", atMost = "<=", greater = ">", less = "<", equal = "==", notEqual = "!="

    func test(_ value: Int, against target: Int) -> Bool {
        switch self {
        case .atLeast: value >= target
        case .atMost: value <= target
        case .greater: value > target
        case .less: value < target
        case .equal: value == target
        case .notEqual: value != target
        }
    }

    /// Reads as the end of "chance of …", e.g. "15 or more".
    func phrase(_ target: Int) -> String {
        switch self {
        case .atLeast: "\(target) or more"
        case .atMost: "\(target) or less"
        case .greater: "more than \(target)"
        case .less: "less than \(target)"
        case .equal: "exactly \(target)"
        case .notEqual: "anything but \(target)"
        }
    }

    var title: String {
        switch self {
        case .atLeast: "At least"
        case .atMost: "At most"
        case .greater: "Above"
        case .less: "Below"
        case .equal: "Exactly"
        case .notEqual: "Not"
        }
    }
}

/// "Dice showing 5 or more", "dice showing exactly 1": which dice count as hits.
nonisolated struct FaceTest: Hashable, Sendable {
    var comparison = Comparison.atLeast
    var value = 5

    func test(_ face: Int) -> Bool { comparison.test(face, against: value) }
}

// MARK: - Rules

/// Keep/drop, reroll and explode, stored flat (mode + number) so SwiftUI controls
/// bind to them directly and a number survives switching its mode off and on.
nonisolated struct DiceRules: Hashable, Sendable {
    var keepMode = KeepMode.all
    var keepCount = 1

    var rerollMode = RerollMode.off
    var rerollAtMost = 1

    var explodeMode = ExplodeMode.off
    var explodeAtLeast = 6
    /// Explosions add into the same die (Savage-style "aces") instead of
    /// joining the pool as extra dice. Only matters with keep/drop or counting.
    var compounds = false

    /// Explosions per die are capped so a chain always ends. Past ten, the
    /// remaining probability is far below anything a chart can show.
    static let maxExplosions = 10

    /// How many of the pool's values are kept: highest or lowest `n`, or nil for all.
    /// Drops count dice before explosions, so "drop lowest 1" of 4d6 keeps 3.
    func kept(diceCount: Int) -> (highest: Bool, count: Int)? {
        switch keepMode {
        case .all: nil
        case .highest: (true, max(0, keepCount))
        case .lowest: (false, max(0, keepCount))
        case .dropLowest: (true, max(0, diceCount - keepCount))
        case .dropHighest: (false, max(0, diceCount - keepCount))
        }
    }

    /// Values that trigger a reroll are at most this, or nil if none do.
    func rerollLimit(for kind: DieKind) -> Int? {
        guard rerollMode != .off, rerollAtMost >= kind.lowestFace else { return nil }
        // Rerolling "until higher" needs at least one face above the limit.
        if rerollMode == .always && rerollAtMost >= kind.highestFace { return nil }
        return rerollAtMost
    }

    func explodes(_ value: Int, on kind: DieKind) -> Bool {
        guard kind.canExplode else { return false }
        switch explodeMode {
        case .off: return false
        case .onMax: return value == kind.highestFace
        // Never explode on the lowest face, or every roll would chain forever.
        case .atLeast: return value >= max(kind.lowestFace + 1, explodeAtLeast)
        }
    }
}
