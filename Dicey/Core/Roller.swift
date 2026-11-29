//
//  Roller.swift
//  Dicey
//
//  Rolls real, random dice, following the same rules (`DiceRules`) and the same
//  compiled readings (`Program`) as the exact calculator.
//

import Foundation

nonisolated struct RolledDie: Codable, Sendable {
    let kind: DieKind
    /// The roll, or the whole chain when explosions add into this die.
    let rolls: [Int]
    let wasRerolled: Bool
    /// True for a die an explosion added to the pool.
    var isExplosion = false
    var isDropped = false

    var value: Int { rolls.reduce(0, +) }
}

nonisolated struct RollResult: Codable, Sendable {
    let dice: [RolledDie]
    let total: Int
}

nonisolated struct MechanicRoll: Sendable {
    let pools: [[RolledDie]]
    let result: Int
    let outcome: Int?
}

nonisolated enum Roller {
    static func roll(_ config: RollConfig) -> RollResult {
        var rng = SystemRandomNumberGenerator()
        return roll(config, using: &rng)
    }

    static func roll(_ config: RollConfig, using rng: inout some RandomNumberGenerator) -> RollResult {
        guard let program = Program(config.mechanic) else { return RollResult(dice: [], total: config.modifier) }
        let roll = roll(program, using: &rng)
        return RollResult(dice: roll.pools.first ?? [], total: roll.result)
    }

    static func roll(_ program: Program, using rng: inout some RandomNumberGenerator) -> MechanicRoll {
        var slots = [Int](repeating: 0, count: program.slotCount)
        var pools: [[RolledDie]] = []
        for i in program.dice.indices {
            let dice = rollPool(program.dice[i], program.rules[i], using: &rng)
            let kept = dice.filter { !$0.isDropped }.map(\.value).sorted()
            for (j, need) in program.needs[i].enumerated() {
                slots[program.slot(pool: i, need: j)] = need.apply(to: kept)
            }
            pools.append(dice)
        }
        let (result, outcome) = program.run(&slots)
        return MechanicRoll(pools: pools, result: result, outcome: outcome)
    }

    static func rollPool(_ kinds: [DieKind], _ rules: DiceRules,
                         using rng: inout some RandomNumberGenerator) -> [RolledDie] {
        var dice: [RolledDie] = []
        for kind in kinds {
            func face() -> Int { kind.faces.randomElement(using: &rng)! }
            var first = face()
            var rerolled = false
            if let limit = rules.rerollLimit(for: kind), first <= limit {
                rerolled = true
                repeat { first = face() } while rules.rerollMode == .always && first <= limit
            }

            // Explosion rolls are plain rolls: rerolls only apply to the first one.
            var rolls = [first]
            while rolls.count <= DiceRules.maxExplosions, rules.explodes(rolls.last!, on: kind) {
                rolls.append(face())
            }

            if rules.compounds {
                dice.append(RolledDie(kind: kind, rolls: rolls, wasRerolled: rerolled))
            } else {
                dice.append(RolledDie(kind: kind, rolls: [first], wasRerolled: rerolled))
                dice += rolls.dropFirst().map { RolledDie(kind: kind, rolls: [$0], wasRerolled: false, isExplosion: true) }
            }
        }

        if let kept = rules.kept(diceCount: kinds.count), kept.count < dice.count {
            let byValue = dice.indices.sorted { dice[$0].value < dice[$1].value }
            let dropCount = dice.count - kept.count
            for i in kept.highest ? byValue.prefix(dropCount) : byValue.suffix(dropCount) {
                dice[i].isDropped = true
            }
        }
        return dice
    }
}
