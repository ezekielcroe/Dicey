//
//  Mechanic.swift
//  Dicey
//
//  A resolution mechanic, built from four layers:
//
//      Params    numbers the designer varies          skill = 3 in 1...10
//      Pools     named dice and their rules            action = (skill)d6
//      Readings  numbers read from the pools           total = highest(action) + bonus
//      Outcomes  named bands, first match wins         Critical: count(action == 6) >= 2
//
//  Every quick roll is a small mechanic too (see `RollConfig.mechanic`).
//

import Foundation

nonisolated struct Mechanic: Hashable, Sendable {
    var params: [Param] = []
    var pools: [Pool] = []
    var readings: [Reading] = []
    var outcomes: [Outcome] = []

    struct Param: Hashable, Sendable {
        var name: String
        var value: Int
        var range: ClosedRange<Int>
    }

    struct Pool: Hashable, Sendable {
        var name: String
        var groups: [DiceGroup] = []
        var rules = DiceRules()
        /// When set, using the pool as a number counts these dice instead of summing.
        var counts: FaceTest? = nil

        /// What the pool's bare name means in a reading.
        var defaultFunction: PoolFunction { counts.map { .count($0) } ?? .sum }
    }

    struct Reading: Hashable, Sendable {
        var name: String
        var expr: Expr
    }

    struct Outcome: Hashable, Sendable {
        var name: String
        /// nil means "otherwise": it matches anything earlier outcomes didn't.
        var condition: Condition?
    }

    static let maxDice = 100
    static let resultName = "result"

    /// The reading shown as the result: one named `result`, or else the last one.
    /// With no readings, the result is every pool added together.
    var resultExpr: Expr {
        if let reading = readings.first(where: { $0.name == Self.resultName }) ?? readings.last {
            return .name(reading.name)
        }
        return pools.map { Expr.name($0.name) }.reduce(nil) { sum, pool in
            sum.map { .binary(.add, $0, pool) } ?? pool
        } ?? .number(0)
    }

    var names: [String] { params.map(\.name) + pools.map(\.name) + readings.map(\.name) }

    func paramValues(_ overrides: [String: Int] = [:]) -> [String: Int] {
        Dictionary(uniqueKeysWithValues: params.map { ($0.name, overrides[$0.name] ?? $0.value) })
    }

    /// Dice per pool once params are filled in.
    func resolvedDice(_ values: [String: Int]) -> [[DieKind]] {
        pools.map { pool in
            pool.groups.flatMap { group in
                let count = group.countParam.flatMap { values[$0] } ?? group.count
                return Array(repeating: group.kind, count: min(max(count, 0), Self.maxDice))
            }
        }
    }

    /// Problems that stop the mechanic from being calculated, in plain words.
    /// The parser never produces these; the block editor can.
    var issues: [String] {
        var found: [String] = []
        var seen: Set<String> = []
        var defined: Set<String> = []
        for name in names {
            if !seen.insert(name).inserted { found.append("“\(name)” is used for two different things.") }
        }
        defined.formUnion(params.map(\.name))
        for pool in pools {
            for group in pool.groups {
                if let p = group.countParam, !defined.contains(p) {
                    found.append("Pool “\(pool.name)” uses “\(p)”, which isn’t a param.")
                }
            }
            defined.insert(pool.name)
        }
        if pools.isEmpty { found.append("Add a pool of dice.") }
        let poolNames = Set(pools.map(\.name))
        let poolReads = readings.flatMap { $0.expr.poolFunctionNames }
            + outcomes.flatMap { $0.condition?.poolFunctionNames ?? [] }
        for name in Set(poolReads) where !poolNames.contains(name) {
            found.append("“\(name)” is read like a pool of dice, but it isn’t one.")
        }
        for reading in readings {
            for name in reading.expr.referencedNames where !defined.contains(name) {
                found.append("“\(reading.name)” uses “\(name)”, which isn’t defined above it.")
            }
            defined.insert(reading.name)
        }
        for outcome in outcomes {
            for name in outcome.condition?.referencedNames ?? [] where !defined.contains(name) {
                found.append("Outcome “\(outcome.name)” uses “\(name)”, which isn’t defined.")
            }
        }
        return found
    }
}

// MARK: - Editing

nonisolated extension Mechanic {
    /// Renames a param, pool or reading everywhere it's used.
    mutating func rename(_ old: String, to new: String) {
        for i in params.indices where params[i].name == old { params[i].name = new }
        for i in pools.indices {
            if pools[i].name == old { pools[i].name = new }
            for g in pools[i].groups.indices where pools[i].groups[g].countParam == old {
                pools[i].groups[g].countParam = new
            }
        }
        for i in readings.indices {
            if readings[i].name == old { readings[i].name = new }
            readings[i].expr = readings[i].expr.renaming(old, to: new)
        }
        for i in outcomes.indices { outcomes[i].condition = outcomes[i].condition?.renaming(old, to: new) }
    }

    /// A name like `base`, `base2`, `base3`… that isn't taken yet.
    func freshName(_ base: String) -> String {
        var n = 1
        while names.contains(n == 1 ? base : "\(base)\(n)") { n += 1 }
        return n == 1 ? base : "\(base)\(n)"
    }
}

nonisolated extension Expr {
    func renaming(_ old: String, to new: String) -> Expr {
        switch self {
        case .number: self
        case .name(let n): .name(n == old ? new : n)
        case let .pool(n, f): .pool(n == old ? new : n, f)
        case let .binary(op, a, b): .binary(op, a.renaming(old, to: new), b.renaming(old, to: new))
        case let .function(f, args): .function(f, args.map { $0.renaming(old, to: new) })
        case .negate(let e): .negate(e.renaming(old, to: new))
        }
    }
}

nonisolated extension Condition {
    func renaming(_ old: String, to new: String) -> Condition {
        switch self {
        case let .compare(a, c, b): .compare(a.renaming(old, to: new), c, b.renaming(old, to: new))
        case let .and(a, b): .and(a.renaming(old, to: new), b.renaming(old, to: new))
        case let .or(a, b): .or(a.renaming(old, to: new), b.renaming(old, to: new))
        }
    }
}

// MARK: - Pool functions

nonisolated enum PoolFunction: Hashable, Sendable {
    case sum
    /// Sum of the highest / lowest n values (n = 1 is the single highest die).
    case highest(Int), lowest(Int)
    case count(FaceTest)
    /// Size of the largest set of matching dice, and the face of that set.
    case width, height

    /// Additive functions can be totalled die by die, which keeps big pools fast.
    var isAdditive: Bool {
        switch self {
        case .sum, .count: true
        default: false
        }
    }

    /// Applies the function to the values a pool kept, sorted ascending.
    func apply(to values: [Int]) -> Int {
        switch self {
        case .sum: return values.reduce(0, +)
        case .highest(let n): return values.suffix(n).reduce(0, +)
        case .lowest(let n): return values.prefix(n).reduce(0, +)
        case .count(let test): return values.filter(test.test).count
        case .width, .height:
            // Values are sorted, so equal faces sit together. Ties go to the higher face.
            var best = (width: 0, height: 0)
            var i = values.startIndex
            while i < values.endIndex {
                let run = values[i...].prefix { $0 == values[i] }.count
                if run >= best.width { best = (run, values[i]) }
                i += run
            }
            return self == .width ? best.width : best.height
        }
    }
}

// MARK: - Expressions and conditions

nonisolated indirect enum Expr: Hashable, Sendable {
    case number(Int)
    /// A param, a reading, or a pool (meaning its default function).
    case name(String)
    case pool(String, PoolFunction)
    case binary(Operator, Expr, Expr)
    case function(Function, [Expr])
    case negate(Expr)

    enum Operator: String, Sendable { case add = "+", subtract = "-", multiply = "*" }
    enum Function: String, CaseIterable, Sendable { case min, max, abs }

    var referencedNames: Set<String> {
        switch self {
        case .number: []
        case .name(let n), .pool(let n, _): [n]
        case .binary(_, let a, let b): a.referencedNames.union(b.referencedNames)
        case .function(_, let args): args.reduce(into: []) { $0.formUnion($1.referencedNames) }
        case .negate(let e): e.referencedNames
        }
    }
}

nonisolated extension Expr {
    /// Names used as pools in functions like `highest(p)`.
    var poolFunctionNames: [String] {
        switch self {
        case .number, .name: []
        case .pool(let n, _): [n]
        case let .binary(_, a, b): a.poolFunctionNames + b.poolFunctionNames
        case .function(_, let args): args.flatMap(\.poolFunctionNames)
        case .negate(let e): e.poolFunctionNames
        }
    }
}

nonisolated indirect enum Condition: Hashable, Sendable {
    case compare(Expr, Comparison, Expr)
    case and(Condition, Condition)
    case or(Condition, Condition)

    var referencedNames: Set<String> {
        switch self {
        case let .compare(a, _, b): a.referencedNames.union(b.referencedNames)
        case let .and(a, b), let .or(a, b): a.referencedNames.union(b.referencedNames)
        }
    }

    var poolFunctionNames: [String] {
        switch self {
        case let .compare(a, _, b): a.poolFunctionNames + b.poolFunctionNames
        case let .and(a, b), let .or(a, b): a.poolFunctionNames + b.poolFunctionNames
        }
    }
}

// MARK: - Compiled form

/// A mechanic with its params filled in and every name turned into a slot
/// index, ready to run millions of times. Slots hold, in order: the pool
/// readings the mechanic needs, then each reading's value.
nonisolated struct Program: Sendable {
    /// For each pool, the functions the readings and outcomes need from it.
    let needs: [[PoolFunction]]
    let dice: [[DieKind]]
    let rules: [DiceRules]
    let slotCount: Int
    private let readings: [(slot: Int, op: Op)]
    private let result: Op
    private let outcomes: [Test?]

    indirect enum Op: Sendable {
        case constant(Int), slot(Int)
        case binary(Expr.Operator, Op, Op)
        case function(Expr.Function, [Op])
        case negate(Op)
    }

    indirect enum Test: Sendable {
        case compare(Op, Comparison, Op)
        case and(Test, Test), or(Test, Test)
    }

    /// Returns nil when the mechanic has issues (see `Mechanic.issues`).
    init?(_ mechanic: Mechanic, params overrides: [String: Int] = [:]) {
        guard mechanic.issues.isEmpty else { return nil }
        let values = mechanic.paramValues(overrides)
        let poolIndex = Dictionary(uniqueKeysWithValues: mechanic.pools.enumerated().map { ($1.name, $0) })

        // Pass 1: find which functions each pool must provide.
        var needs = Array(repeating: [PoolFunction](), count: mechanic.pools.count)
        func collect(_ e: Expr) {
            switch e {
            case .name(let n): if let i = poolIndex[n] { add(mechanic.pools[i].defaultFunction, i) }
            case .pool(let n, let f): if let i = poolIndex[n] { add(f, i) }
            case .binary(_, let a, let b): collect(a); collect(b)
            case .function(_, let args): args.forEach(collect)
            case .negate(let e): collect(e)
            case .number: break
            }
        }
        func add(_ f: PoolFunction, _ i: Int) { if !needs[i].contains(f) { needs[i].append(f) } }
        func collect(_ c: Condition) {
            switch c {
            case let .compare(a, _, b): collect(a); collect(b)
            case let .and(a, b), let .or(a, b): collect(a); collect(b)
            }
        }
        mechanic.readings.forEach { collect($0.expr) }
        mechanic.outcomes.forEach { $0.condition.map(collect) }
        collect(mechanic.resultExpr)

        // Pass 2: lay out slots and compile.
        var slotOf: [String: Int] = [:]    // "pool/index" and reading names
        var next = 0
        for (i, fs) in needs.enumerated() {
            for f in fs { slotOf["\(i)/\(f)"] = next; next += 1 }
        }
        func compile(_ e: Expr) -> Op {
            switch e {
            case .number(let n): return .constant(n)
            case .name(let n):
                if let v = values[n] { return .constant(v) }
                if let i = poolIndex[n] { return .slot(slotOf["\(i)/\(mechanic.pools[i].defaultFunction)"]!) }
                return .slot(slotOf[n]!)
            case .pool(let n, let f): return .slot(slotOf["\(poolIndex[n]!)/\(f)"]!)
            case let .binary(op, a, b): return .binary(op, compile(a), compile(b))
            case let .function(f, args): return .function(f, args.map(compile))
            case .negate(let e): return .negate(compile(e))
            }
        }
        func compile(_ c: Condition) -> Test {
            switch c {
            case let .compare(a, cmp, b): .compare(compile(a), cmp, compile(b))
            case let .and(a, b): .and(compile(a), compile(b))
            case let .or(a, b): .or(compile(a), compile(b))
            }
        }
        var readings: [(Int, Op)] = []
        for reading in mechanic.readings {
            let op = compile(reading.expr)
            slotOf[reading.name] = next
            readings.append((next, op))
            next += 1
        }

        self.needs = needs
        self.dice = mechanic.resolvedDice(values)
        self.rules = mechanic.pools.map(\.rules)
        self.slotCount = next
        self.readings = readings
        self.result = compile(mechanic.resultExpr)
        self.outcomes = mechanic.outcomes.map { $0.condition.map(compile) }
    }

    var outcomeCount: Int { outcomes.count }

    /// Fills in the readings, given the pool slots, and classifies the outcome.
    func run(_ slots: inout [Int]) -> (result: Int, outcome: Int?) {
        for (slot, op) in readings { slots[slot] = eval(op, slots) }
        let outcome = outcomes.firstIndex { $0.map { check($0, slots) } ?? true }
        return (eval(result, slots), outcome)
    }

    /// The slot where pool `pool`'s `need`-th function goes.
    func slot(pool: Int, need: Int) -> Int {
        needs[..<pool].reduce(0) { $0 + $1.count } + need
    }

    private func eval(_ op: Op, _ s: [Int]) -> Int {
        switch op {
        case .constant(let n): return n
        case .slot(let i): return s[i]
        case let .binary(o, a, b):
            let (x, y) = (eval(a, s), eval(b, s))
            switch o {
            case .add: return x &+ y
            case .subtract: return x &- y
            case .multiply: return x &* y
            }
        case let .function(f, args):
            let v = args.map { eval($0, s) }
            switch f {
            case .min: return v.min() ?? 0
            case .max: return v.max() ?? 0
            case .abs: return Swift.abs(v.first ?? 0)
            }
        case .negate(let a): return -eval(a, s)
        }
    }

    private func check(_ t: Test, _ s: [Int]) -> Bool {
        switch t {
        case let .compare(a, cmp, b): cmp.test(eval(a, s), against: eval(b, s))
        case let .and(a, b): check(a, s) && check(b, s)
        case let .or(a, b): check(a, s) || check(b, s)
        }
    }
}
