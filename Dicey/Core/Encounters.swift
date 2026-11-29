//
//  Encounters.swift
//  Dicey
//
//  What happens over many rolls, worked out exactly:
//
//      Battle   two sides trade attacks until one is down. Each attack is any
//               mechanic; its outcomes deal damage rolls.
//      Race     roll a mechanic until a progress clock or a danger clock fills.
//      Out of N how often an outcome comes up across a number of rolls.
//

import Foundation

// MARK: - Battle

nonisolated struct Combatant: Codable, Sendable, Hashable {
    var name: String
    var hp: Int
    /// Attacks each round, e.g. 3 for a pack of three wolves attacking one target.
    var attacks = 1
    /// The attack roll, as mechanic text.
    var attack: String
    /// Values for the attack's params, e.g. the target's armour.
    var params: [String: Int] = [:]
    /// Damage notation for each outcome of the attack; outcomes not listed deal none.
    var damage: [String: String] = [:]

    var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? "Unnamed" : trimmed
    }

    static let d20Attack = Template.all.first { $0.name == "d20 attack" }!.text

    static let hero = Combatant(name: "Hero", hp: 30, attack: d20Attack, params: ["bonus": 5, "ac": 15],
                                damage: ["Critical hit": "2d8+3", "Hit": "1d8+3"])
    static let foe = Combatant(name: "Ogre", hp: 45, attack: d20Attack, params: ["bonus": 6, "ac": 16],
                               damage: ["Critical hit": "4d8+4", "Hit": "2d8+4"])
}

nonisolated struct Battle: Codable, Sendable, Hashable {
    var first = Combatant.hero
    var second = Combatant.foe
    var initiative = Initiative.random

    enum Initiative: String, CaseIterable, Codable, Sendable {
        case first, second, random
    }
}

nonisolated struct BattleResult: Sendable {
    /// Damage each side deals in one round.
    let firstDamage: Distribution
    let secondDamage: Distribution
    /// Chance each side has dropped the other at exactly round n (index 0 is round 1).
    let firstDrops: [Double]
    let secondDrops: [Double]
    let firstWins: Double
    let secondWins: Double
    /// Still going after `BattleMath.maxRounds`.
    var undecided: Double { max(0, 1 - firstWins - secondWins) }
}

nonisolated enum BattleMath {
    /// Fights longer than this are reported as undecided.
    static let maxRounds = 60

    static func analyse(_ battle: Battle) async -> BattleResult? {
        let work = Task.detached(priority: .userInitiated) { calculate(battle) }
        return await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
    }

    static func calculate(_ battle: Battle) -> BattleResult? {
        guard let a = damagePerRound(battle.first), let b = damagePerRound(battle.second) else { return nil }
        let firstDrops = roundsToDrop(hp: battle.second.hp, damage: a)
        let secondDrops = roundsToDrop(hp: battle.first.hp, damage: b)
        let (first, second) = winChances(firstDrops, secondDrops, battle.initiative)
        return BattleResult(firstDamage: a, secondDamage: b, firstDrops: firstDrops, secondDrops: secondDrops,
                            firstWins: first, secondWins: second)
    }

    /// Damage from one attack: each outcome's damage roll, weighted by how often
    /// that outcome happens. Negative damage counts as none.
    static func damagePerAttack(_ c: Combatant) -> Distribution? {
        guard let attack = try? Notation.parseMechanic(c.attack),
              let result = Engine.calculate(attack, params: c.params) else { return nil }
        var parts: [(Distribution, Double)] = []
        for (outcome, p) in zip(attack.outcomes, result.outcomeChances) where p > 0 {
            let damage = c.damage[outcome.name].flatMap(damageRoll) ?? .constant(0)
            parts.append((damage.clamped(atLeast: 0), p))
        }
        let claimed = parts.reduce(0) { $0 + $1.1 }
        if claimed < 1 - 1e-12 { parts.append((.constant(0), 1 - claimed)) }
        return Distribution.mixture(parts)
    }

    /// A damage roll like `2d6+3`, or a flat number like `4`.
    static func damageRoll(_ text: String) -> Distribution? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if let flat = Int(trimmed) { return .constant(flat) }
        guard let roll = try? Notation.parse(trimmed) else { return nil }
        return Engine.calculate(roll.mechanic)?.result
    }

    static func damagePerRound(_ c: Combatant) -> Distribution? {
        guard let one = damagePerAttack(c) else { return nil }
        return (0..<max(0, c.attacks)).reduce(Distribution.constant(0)) { total, _ in total.adding(one) }
    }

    /// Chance the target first drops to 0 HP at each round. Walks the damage
    /// taken so far, round by round, until nearly every fight is over.
    static func roundsToDrop(hp: Int, damage: Distribution) -> [Double] {
        guard hp > 0 else { return [1] }
        var alive = [Double](repeating: 0, count: hp)   // alive[t] = chance of having taken t damage
        alive[0] = 1
        var drops: [Double] = []
        for _ in 0..<maxRounds {
            var next = [Double](repeating: 0, count: hp)
            var down = 0.0
            for (taken, p) in alive.enumerated() where p > 1e-15 {
                for (i, q) in damage.probabilities.enumerated() where q > 0 {
                    let total = taken + damage.lowest + i
                    if total >= hp { down += p * q } else { next[max(0, total)] += p * q }
                }
            }
            drops.append(down)
            alive = next
            if alive.reduce(0, +) < 1e-12 || Task.isCancelled { break }
        }
        return drops
    }

    /// Who drops the other first. Whoever acts first in a round wins a same-round finish.
    static func winChances(_ a: [Double], _ b: [Double], _ initiative: Battle.Initiative) -> (Double, Double) {
        func wins(_ mine: [Double], _ theirs: [Double], actingFirst: Bool) -> Double {
            var theirsBefore = 0.0   // chance they've already finished before this round
            var total = 0.0
            for n in mine.indices {
                let theirsThisRound = n < theirs.count ? theirs[n] : 0
                let stillStanding = 1 - theirsBefore - (actingFirst ? 0 : theirsThisRound)
                total += mine[n] * max(0, stillStanding)
                theirsBefore += theirsThisRound
            }
            return total
        }
        switch initiative {
        case .first: return (wins(a, b, actingFirst: true), wins(b, a, actingFirst: false))
        case .second: return (wins(a, b, actingFirst: false), wins(b, a, actingFirst: true))
        case .random:
            let (a1, b1) = winChances(a, b, .first)
            let (a2, b2) = winChances(a, b, .second)
            return ((a1 + a2) / 2, (b1 + b2) / 2)
        }
    }
}

nonisolated extension BattleResult {
    /// "Hero deals 4.4 a round and usually drops Ogre by round 11, 9 in 10 fights by round 16."
    func sentences(_ b: Battle) -> [String] {
        func line(_ name: String, _ target: String, _ damage: Distribution, _ drops: [Double]) -> String {
            let perRound = damage.mean.formatted(.number.precision(.fractionLength(1)))
            guard let median = drops.step(reaching: 0.5) else {
                return "\(name) deals \(perRound) a round and rarely drops \(target) within \(BattleMath.maxRounds) rounds."
            }
            let late = drops.step(reaching: 0.9).map { ", 9 in 10 fights by round \($0)" } ?? ""
            return "\(name) deals \(perRound) a round and usually drops \(target) by round \(median)\(late)."
        }
        let (a, c) = (b.first.displayName, b.second.displayName)
        var out = [line(a, c, firstDamage, firstDrops), line(c, a, secondDamage, secondDrops)]
        if undecided > 0.0005 {
            out.append("\(undecided.percent) of fights are still going after \(BattleMath.maxRounds) rounds.")
        }
        return out
    }

    /// Everything needed to reproduce and read the result, as plain text for notes.
    func report(_ b: Battle) -> String {
        func side(_ c: Combatant) -> String {
            let params = c.params.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", ")
            let damage = c.damage.filter { !$0.value.trimmingCharacters(in: .whitespaces).isEmpty }
                .sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", ")
            let attacks = c.attacks == 1 ? "1 attack" : "\(c.attacks) attacks"
            return "\(c.displayName): \(c.hp) HP, \(attacks) a round" + (params.isEmpty ? "" : " (\(params))")
                + (damage.isEmpty ? "" : "; damage \(damage)")
        }
        let order = switch b.initiative {
        case .first: "\(b.first.displayName) acts first."
        case .second: "\(b.second.displayName) acts first."
        case .random: "Either side may act first."
        }
        return ([
            "\(b.first.displayName) vs \(b.second.displayName)",
            "\(b.first.displayName) wins \(firstWins.percent); \(b.second.displayName) wins \(secondWins.percent).",
        ] + sentences(b) + ["", side(b.first), side(b.second), order, "Exact odds, calculated with Dicey."])
            .joined(separator: "\n")
    }
}

// MARK: - Race

/// Roll until one clock fills: progress (good) or danger (bad).
nonisolated struct RaceSetup: Codable, Sendable, Hashable {
    var progress = 6
    var danger = 4
    /// Segments each outcome fills, by outcome name.
    var ticks: [String: Ticks] = [:]

    struct Ticks: Codable, Sendable, Hashable {
        var progress = 0
        var danger = 0
    }

    /// Successes tick progress and everything else ticks danger, to start from.
    static func starting(for m: Mechanic) -> RaceSetup {
        let good: Set<String> = if case .outcomes(let s) = Metric.defaultFocus(m) { s } else { [] }
        return RaceSetup(ticks: Dictionary(uniqueKeysWithValues: m.outcomes.map {
            ($0.name, good.contains($0.name) ? Ticks(progress: 1) : Ticks(danger: 1))
        }))
    }
}

nonisolated struct RaceResult: Sendable {
    let progressWins: Double
    let dangerWins: Double
    /// Chance the race ends on exactly roll n (index 0 is the first roll).
    let endsOnRoll: [Double]
    var unfinished: Double { max(0, 1 - progressWins - dangerWins) }
}

nonisolated enum RaceMath {
    static let maxRolls = 200

    /// Exact, by tracking the chance of every (progress, danger) pair roll by roll.
    /// When one roll fills both clocks, progress counts first.
    static func race(_ setup: RaceSetup, outcomes: [(name: String, chance: Double)]) -> RaceResult {
        let (pSize, dSize) = (max(1, setup.progress), max(1, setup.danger))
        var states = [[Double]](repeating: [Double](repeating: 0, count: dSize), count: pSize)
        states[0][0] = 1
        var won = 0.0, lost = 0.0
        var ends: [Double] = []
        for _ in 0..<maxRolls {
            var next = [[Double]](repeating: [Double](repeating: 0, count: dSize), count: pSize)
            var endedNow = 0.0
            for p in 0..<pSize {
                for d in 0..<dSize where states[p][d] > 1e-15 {
                    for (name, chance) in outcomes where chance > 0 {
                        let t = setup.ticks[name] ?? RaceSetup.Ticks()
                        let mass = states[p][d] * chance
                        if p + t.progress >= pSize { won += mass; endedNow += mass }
                        else if d + t.danger >= dSize { lost += mass; endedNow += mass }
                        else { next[max(0, p + t.progress)][max(0, d + t.danger)] += mass }
                    }
                }
            }
            ends.append(endedNow)
            states = next
            if states.joined().reduce(0, +) < 1e-12 { break }
        }
        return RaceResult(progressWins: won, dangerWins: lost, endsOnRoll: ends)
    }

    /// Chance of exactly k successes in n tries, for k = 0…n.
    static func binomial(_ n: Int, _ p: Double) -> [Double] {
        (0...max(0, n)).map { k in
            // log space keeps big n stable.
            let logChoose = lgamma(Double(n + 1)) - lgamma(Double(k + 1)) - lgamma(Double(n - k + 1))
            let a = k == 0 ? 0 : Double(k) * log(p)
            let b = n - k == 0 ? 0 : Double(n - k) * log(1 - p)
            return p <= 0 ? (k == 0 ? 1 : 0) : p >= 1 ? (k == n ? 1 : 0) : exp(logChoose + a + b)
        }
    }
}

// MARK: - Helpers

nonisolated extension [Double] {
    /// Given the chance of finishing at each step, the first step (counting
    /// from 1) by which it's finished with at least chance `q`.
    func step(reaching q: Double) -> Int? {
        var total = 0.0
        for (i, p) in enumerated() {
            total += p
            if total >= q - 1e-12 { return i + 1 }
        }
        return nil
    }
}

nonisolated extension Distribution {
    /// Picks one of several distributions with the given weights (summing to 1).
    static func mixture(_ parts: [(Distribution, Double)]) -> Distribution {
        var weights: [Int: Double] = [:]
        for (d, w) in parts where w > 0 {
            for (i, p) in d.probabilities.enumerated() where p > 0 { weights[d.lowest + i, default: 0] += w * p }
        }
        return weights.isEmpty ? .constant(0) : Distribution(weights, isExact: parts.allSatisfy { $0.0.isExact })
    }

    /// Every result below `floor` counts as `floor`.
    func clamped(atLeast floor: Int) -> Distribution {
        guard lowest < floor else { return self }
        var weights: [Int: Double] = [:]
        for (i, p) in probabilities.enumerated() { weights[max(floor, lowest + i), default: 0] += p }
        return Distribution(weights, isExact: isExact)
    }
}
