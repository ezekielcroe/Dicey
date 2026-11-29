//
//  Engine.swift
//  Dicey
//
//  Exact odds for any mechanic. The approach, step by step:
//
//  1. Each die becomes a distribution over the values it leaves in the pool,
//     with rerolls and explosions folded in.
//  2. Each pool becomes a distribution over only what the readings need from it
//     (e.g. just its sum, or its highest die and how many 6s). Tracking less
//     keeps the number of states small, so big pools stay fast.
//  3. Pools are independent, so every combination of their states is visited
//     once, run through the compiled readings, and sorted into outcomes.
//
//  Anything too big to enumerate falls back to rolling 50,000 times.
//

import Foundation

nonisolated struct MechanicResult: Sendable {
    let result: Distribution
    /// Chance of each outcome, in the mechanic's order.
    let outcomeChances: [Double]
    /// For each outcome, the chance of each result value landing in it.
    let resultByOutcome: [[Int: Double]]
    var isExact: Bool { result.isExact }
}

nonisolated enum Engine {
    /// More states than these and the mechanic is simulated instead.
    static let poolStateLimit = 300_000
    static let combinationLimit = 3_000_000
    static let simulationRolls = 50_000

    /// Calculates off the main thread. Cancelling the calling task stops the work.
    static func evaluate(_ mechanic: Mechanic, params: [String: Int] = [:]) async -> MechanicResult? {
        let work = Task.detached(priority: .userInitiated) { calculate(mechanic, params: params) }
        return await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
    }

    static func distribution(of config: RollConfig) async -> Distribution? {
        guard !config.isEmpty else { return nil }
        return await evaluate(config.mechanic)?.result
    }

    static func calculate(_ mechanic: Mechanic, params: [String: Int] = [:],
                          cache: PoolCache = PoolCache()) -> MechanicResult? {
        guard let program = Program(mechanic, params: params) else { return nil }
        return exact(program, cache: cache) ?? simulate(program)
    }

    // MARK: Exact

    static func exact(_ program: Program, cache: PoolCache = PoolCache()) -> MechanicResult? {
        var pools: [[(state: [Int], p: Double)]] = []
        for i in program.dice.indices {
            guard let dist = cache.pool(program.dice[i], program.rules[i], program.needs[i]) else { return nil }
            pools.append(dist.map { ($0.key, $0.value) })
        }
        guard pools.reduce(1.0, { $0 * Double($1.count) }) <= Double(combinationLimit) else { return nil }

        var tally = Tally(outcomes: program.outcomeCount)
        var slots = [Int](repeating: 0, count: program.slotCount)
        var visited = 0
        var cancelled = false

        func visit(_ i: Int, _ p: Double) {
            guard !cancelled else { return }
            if i == pools.count {
                let (result, outcome) = program.run(&slots)
                tally.add(result, outcome, p)
                visited += 1
                if visited % 50_000 == 0 && Task.isCancelled { cancelled = true }
                return
            }
            let base = program.slot(pool: i, need: 0)
            for (state, q) in pools[i] {
                for (j, v) in state.enumerated() { slots[base + j] = v }
                visit(i + 1, p * q)
            }
        }
        visit(0, 1)
        return cancelled ? nil : tally.result(isExact: true)
    }

    // MARK: Simulation

    static func simulate(_ program: Program, rolls: Int = simulationRolls) -> MechanicResult? {
        var rng = SystemRandomNumberGenerator()
        var tally = Tally(outcomes: program.outcomeCount)
        for i in 0..<rolls {
            if i % 1_000 == 0 && Task.isCancelled { return nil }
            let roll = Roller.roll(program, using: &rng)
            tally.add(roll.result, roll.outcome, 1)
        }
        return tally.result(isExact: false)
    }

    private struct Tally {
        var results: [Int: Double] = [:]
        var outcomes: [Double]
        var byOutcome: [[Int: Double]]

        init(outcomes count: Int) {
            outcomes = Array(repeating: 0, count: count)
            byOutcome = Array(repeating: [:], count: count)
        }

        mutating func add(_ result: Int, _ outcome: Int?, _ p: Double) {
            results[result, default: 0] += p
            if let outcome {
                outcomes[outcome] += p
                byOutcome[outcome][result, default: 0] += p
            }
        }

        func result(isExact: Bool) -> MechanicResult {
            let total = results.values.reduce(0, +)
            return MechanicResult(result: Distribution(results, isExact: isExact),
                                  outcomeChances: outcomes.map { $0 / total },
                                  resultByOutcome: byOutcome.map { $0.mapValues { $0 / total } })
        }
    }
}

// MARK: - Design tools

/// What a design tool measures: the chance of some outcomes together, or the average result.
nonisolated enum Metric: Hashable, Sendable {
    case outcomes(Set<String>)
    case average

    func value(_ r: MechanicResult, _ m: Mechanic) -> Double {
        switch self {
        case .average: r.result.mean
        case .outcomes(let names):
            zip(m.outcomes, r.outcomeChances).filter { names.contains($0.0.name) }.map(\.1).reduce(0, +)
        }
    }

    func format(_ v: Double) -> String {
        self == .average ? v.formatted(.number.precision(.fractionLength(1))) : v.percent
    }

    /// The outcomes before the first that reads like a failure, or the first outcome.
    static func defaultFocus(_ m: Mechanic) -> Metric {
        guard let first = m.outcomes.first else { return .average }
        let lead = m.outcomes.prefix { !["fail", "miss", "botch"].contains(where: $0.name.lowercased().contains) }
        return .outcomes(Set((lead.isEmpty ? [first] : Array(lead)).map(\.name)))
    }
}

nonisolated extension Engine {
    /// Evaluates the mechanic at many param settings, sharing pool calculations.
    /// Each setting is laid over `base`. Returns nil if cancelled.
    static func sweep(_ m: Mechanic, base: [String: Int], settings: [[String: Int]]) async -> [MechanicResult?]? {
        let work = Task.detached(priority: .userInitiated) { () -> [MechanicResult?]? in
            let cache = PoolCache()
            var out: [MechanicResult?] = []
            for setting in settings {
                if Task.isCancelled { return nil }
                out.append(calculate(m, params: base.merging(setting) { $1 }, cache: cache))
            }
            return out
        }
        return await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
    }
}

// MARK: - Pools

/// Remembers pool distributions, so sweeping a param that only appears in
/// readings (a bonus, a DC) never recalculates the dice. Use one per task.
nonisolated final class PoolCache {
    private struct Key: Hashable {
        let dice: [DieKind]
        let rules: DiceRules
        let needs: [PoolFunction]
    }
    private var pools: [Key: [[Int]: Double]?] = [:]
    private var dieRolls: [DieKind: [(values: [Int], p: Double)]] = [:]

    func pool(_ dice: [DieKind], _ rules: DiceRules, _ needs: [PoolFunction]) -> [[Int]: Double]? {
        let key = Key(dice: dice, rules: rules, needs: needs)
        if let cached = pools[key] { return cached }
        let rolls = Dictionary(uniqueKeysWithValues: Set(dice).map { ($0, Self.dieRolls($0, rules)) })
        let dist = Self.pool(dice.map { rolls[$0]! }, rules, needs)
        pools[key] = dist
        return dist
    }

    /// Distribution over what the pool's needs read, as one vector per state.
    private static func pool(_ dice: [[(values: [Int], p: Double)]], _ rules: DiceRules,
                             _ needs: [PoolFunction]) -> [[Int]: Double]? {
        let kept = rules.kept(diceCount: dice.count)

        // Fastest path: a single sum or count is a plain convolution of arrays.
        if kept == nil, needs.count == 1, needs[0].isAdditive {
            var total = Distribution.constant(0)
            for die in dice {
                if Task.isCancelled { return nil }
                var weights: [Int: Double] = [:]
                for (values, p) in die { weights[needs[0].apply(to: values), default: 0] += p }
                total = total.adding(Distribution(weights))
            }
            var out: [[Int]: Double] = [:]
            for (i, p) in total.probabilities.enumerated() where p > 0 { out[[total.lowest + i]] = p }
            return out
        }

        // Fast path: sums and counts over every die just add up, die by die.
        if kept == nil && needs.allSatisfy(\.isAdditive) {
            var states: [[Int]: Double] = [Array(repeating: 0, count: needs.count): 1]
            for die in dice {
                let scores = die.map { roll in (needs.map { $0.apply(to: roll.values) }, roll.p) }
                var next: [[Int]: Double] = [:]
                for (state, p) in states {
                    for (score, q) in scores {
                        next[zip(state, score).map(+), default: 0] += p * q
                    }
                }
                if next.count > Engine.poolStateLimit || Task.isCancelled { return nil }
                states = next
            }
            return states
        }

        // General path: track running totals for additive needs, plus the
        // highest and lowest few values in sorted order. Keep/drop and sets
        // need the values themselves; everything else only needs the edges.
        let full = needs.contains { $0 == .width || $0 == .height }
        let topBound: Int
        let bottomBound: Int
        if let kept {
            (topBound, bottomBound) = kept.highest ? (kept.count, 0) : (0, kept.count)
        } else if full {
            (topBound, bottomBound) = (.max, 0)
        } else {
            topBound = needs.compactMap { if case .highest(let n) = $0 { n } else { nil } }.max() ?? 0
            bottomBound = needs.compactMap { if case .lowest(let n) = $0 { n } else { nil } }.max() ?? 0
        }
        let totals = kept == nil && !full ? needs.indices.filter { needs[$0].isAdditive } : []

        struct State: Hashable { var totals: [Int]; var top: [Int]; var bottom: [Int] }
        var states: [State: Double] = [State(totals: totals.map { _ in 0 }, top: [], bottom: []): 1]
        for die in dice {
            var next: [State: Double] = [:]
            for (state, p) in states {
                for (values, q) in die {
                    var s = state
                    for (k, i) in totals.enumerated() { s.totals[k] += needs[i].apply(to: values) }
                    for v in values {
                        if topBound > 0 {
                            s.top.insert(v, at: s.top.firstIndex { $0 >= v } ?? s.top.count)
                            if s.top.count > topBound { s.top.removeFirst() }
                        }
                        if bottomBound > 0 {
                            s.bottom.insert(v, at: s.bottom.firstIndex { $0 >= v } ?? s.bottom.count)
                            if s.bottom.count > bottomBound { s.bottom.removeLast() }
                        }
                    }
                    next[s, default: 0] += p * q
                }
            }
            if next.count > Engine.poolStateLimit || Task.isCancelled { return nil }
            states = next
        }

        var out: [[Int]: Double] = [:]
        for (state, p) in states {
            let vector = needs.indices.map { i -> Int in
                if let k = totals.firstIndex(of: i) { return state.totals[k] }
                if kept != nil { return needs[i].apply(to: kept!.highest ? state.top : state.bottom) }
                if case .lowest = needs[i] { return needs[i].apply(to: state.bottom) }
                return needs[i].apply(to: state.top)
            }
            out[vector, default: 0] += p
        }
        return out
    }

    // MARK: One die

    /// What one die leaves in the pool: one value, or several when explosions
    /// add extra dice. Each list is sorted, so equal pools share a state.
    static func dieRolls(_ kind: DieKind, _ rules: DiceRules) -> [(values: [Int], p: Double)] {
        var raw: [Int: Double] = [:]
        for face in kind.faces { raw[face, default: 0] += 1 / Double(kind.faces.count) }

        // First roll, with rerolls applied.
        var first = raw
        if let limit = rules.rerollLimit(for: kind) {
            let low = raw.filter { $0.key <= limit }.values.reduce(0, +)
            for (v, p) in raw {
                switch rules.rerollMode {
                // A low roll is replaced by a fresh roll, which can be anything.
                case .once: first[v] = p * ((v > limit ? 1 : 0) + low)
                // Rerolling until higher leaves only the faces above the limit.
                default: first[v] = v > limit ? p / (1 - low) : 0
                }
            }
        }

        guard raw.keys.contains(where: { rules.explodes($0, on: kind) }) else {
            return first.filter { $0.value > 0 }.map { ([$0.key], $0.value) }
        }

        // Explosions, built from the last allowed roll backwards: `chain` is what
        // everything from the next explosion onward leaves in the pool.
        var chain = raw.map { ([$0.key], $0.value) }
        for _ in 1..<DiceRules.maxExplosions {
            chain = continuing(raw, into: chain, kind, rules)
        }
        return continuing(first, into: chain, kind, rules)
    }

    private static func continuing(_ rolls: [Int: Double], into chain: [(values: [Int], p: Double)],
                                   _ kind: DieKind, _ rules: DiceRules) -> [(values: [Int], p: Double)] {
        var out: [[Int]: Double] = [:]
        for (v, p) in rolls where p > 0 {
            guard rules.explodes(v, on: kind) else { out[[v], default: 0] += p; continue }
            // Chains this unlikely can't show on a chart; dropping them keeps states few.
            for (rest, q) in chain where p * q > 1e-13 {
                let values = rules.compounds ? [v + rest[0]] : ([v] + rest).sorted()
                out[values, default: 0] += p * q
            }
        }
        return out.map { ($0.key, $0.value) }
    }
}

// MARK: - Opposed rolls

nonisolated enum TieRule: String, CaseIterable, Codable, Sendable {
    case draw = "Ties are draws", first = "First side wins ties", second = "Second side wins ties"
}

nonisolated struct Contest: Sendable {
    let first: Distribution
    let second: Distribution
    /// first − second
    let margin: Distribution

    init(_ first: Distribution, _ second: Distribution) {
        self.first = first
        self.second = second
        margin = first.adding(second.negated())
    }

    var tie: Double { margin.p(0) }

    func firstWins(_ rule: TieRule) -> Double {
        margin.chance(.greater, 0) + (rule == .first ? tie : 0)
    }

    func secondWins(_ rule: TieRule) -> Double {
        margin.chance(.less, 0) + (rule == .second ? tie : 0)
    }
}
