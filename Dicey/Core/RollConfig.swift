//
//  RollConfig.swift
//  Dicey
//
//  A quick roll: one pool of dice, a modifier, and an optional goal. It's what
//  the Roll and Versus tabs edit; for calculating, it becomes a small mechanic.
//

import Foundation

nonisolated struct RollConfig: Hashable, Sendable {
    var groups: [DiceGroup] = []
    var rules = DiceRules()
    var modifier = 0

    /// When on, the result counts the dice that pass `success` instead of summing them.
    var countsSuccesses = false
    var success = FaceTest()

    var hasGoal = false
    var goalComparison = Comparison.atLeast
    var goalTarget = 10

    static let maxDice = Mechanic.maxDice

    var diceCount: Int { groups.diceCount }
    var isEmpty: Bool { groups.isEmpty }

    var goal: (comparison: Comparison, target: Int)? {
        hasGoal ? (goalComparison, goalTarget) : nil
    }

    func isSuccess(_ total: Int) -> Bool? {
        goal.map { $0.comparison.test(total, against: $0.target) }
    }

    /// The same roll as a mechanic: one pool, a `result` reading, and
    /// Success/Miss outcomes when there's a goal.
    var mechanic: Mechanic {
        let pool = Mechanic.Pool(name: "roll", groups: groups, rules: rules,
                                 counts: countsSuccesses ? success : nil)
        let total: Expr = modifier == 0 ? .name("roll")
            : .binary(modifier > 0 ? .add : .subtract, .name("roll"), .number(abs(modifier)))
        var mechanic = Mechanic(pools: [pool], readings: [.init(name: Mechanic.resultName, expr: total)])
        if let goal {
            mechanic.outcomes = [
                .init(name: "Success", condition: .compare(.name(Mechanic.resultName), goal.comparison, .number(goal.target))),
                .init(name: "Miss", condition: nil),
            ]
        }
        return mechanic
    }
}

/// Saved as its notation text rather than field by field: saved rolls stay
/// readable, and a future version can add rules without breaking old data.
nonisolated extension RollConfig: Codable {
    init(from decoder: Decoder) throws {
        let text = try decoder.singleValueContainer().decode(String.self)
        self = (try? Notation.parse(text)) ?? RollConfig()
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(Notation.format(self))
    }
}
