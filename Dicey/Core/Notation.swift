//
//  Notation.swift
//  Dicey
//
//  Rolls and mechanics as text. Dice terms use the modifiers popularised by
//  Foundry VTT, and the same terms work in quick rolls and mechanic pools:
//
//      4d6kh3  4d6dl1       keep highest 3 / drop lowest 1 (also kl, dh)
//      2d6r<=2  2d6rr<=2    reroll 2 or less once / until higher
//      3d6x  1d10x>=9       explode into extra dice (! works too)
//      2d6!!                explode, adding into the same die
//      5d10cs>=8  6d6cs=1   count dice showing 8 or more / exactly 1
//      3d{0,0,1,1,2,3}      custom faces; (skill)d6 takes its count from a param
//
//  A quick roll is one line, with an optional goal after a space: `1d20+5 >= 15`.
//  A mechanic is one statement per line:
//
//      param bonus = 2 in -5...10
//      hope = 1d12
//      fear = 1d12
//      total = hope + fear + bonus
//      Critical: hope == fear
//      Success: total >= 12
//      Failure: otherwise
//
//  Formatting a roll or mechanic and parsing the text back gives the same value.
//

import Foundation

nonisolated enum Notation {

    struct ParseError: Error, Equatable {
        let message: String
        /// 1-based line in a mechanic, if the error belongs to one line.
        var line: Int? = nil
    }

    // MARK: - Quick rolls

    static func format(_ c: RollConfig) -> String {
        guard !c.isEmpty else { return c.modifier == 0 ? "" : "\(c.modifier)" }
        var text = format(c.groups, c.rules, counts: c.countsSuccesses ? c.success : nil)
        if c.modifier != 0 { text += c.modifier > 0 ? "+\(c.modifier)" : "\(c.modifier)" }
        if c.hasGoal { text += " \(c.goalComparison.rawValue) \(c.goalTarget)" }
        return text
    }

    static func parse(_ text: String) throws(ParseError) -> RollConfig {
        var cursor = Cursor(text)
        cursor.skipSpaces()
        guard cursor.current != nil else { throw ParseError(message: "Type a roll, like 4d6kh3+2.") }

        var pool = PoolBuilder()
        var modifier = 0
        var sign = 1
        if cursor.take("-") { sign = -1 } else { _ = cursor.take("+") }
        repeat {
            cursor.skipSpaces()
            if let constant = try pool.term(&cursor, sign: sign, allowConstant: true) {
                modifier += constant
            }
            cursor.skipSpaces()
            if cursor.take("+") { sign = 1 } else if cursor.take("-") { sign = -1 } else { break }
        } while true

        var config = RollConfig(groups: try pool.groups(), rules: pool.rules, modifier: modifier)
        if let counts = pool.counts {
            config.countsSuccesses = true
            config.success = counts
        }
        if let comparison = cursor.comparison() {
            config.hasGoal = true
            config.goalComparison = comparison
            config.goalTarget = try cursor.signedNumber()
        }
        cursor.skipSpaces()
        if let c = cursor.current { throw cursor.unexpected(c) }
        if config.groups.contains(where: { $0.countParam != nil }) {
            throw ParseError(message: "Param-sized pools only work in a mechanic.")
        }
        return config
    }

    // MARK: - Dice terms

    static func format(_ groups: [DiceGroup], _ rules: DiceRules, counts: FaceTest?) -> String {
        var text = groups.map { "\($0.countParam.map { "(\($0))" } ?? "\($0.count)")\($0.kind.label)" }
            .joined(separator: "+")
        switch rules.keepMode {
        case .all: break
        case .highest: text += "kh\(rules.keepCount)"
        case .lowest: text += "kl\(rules.keepCount)"
        case .dropLowest: text += "dl\(rules.keepCount)"
        case .dropHighest: text += "dh\(rules.keepCount)"
        }
        switch rules.rerollMode {
        case .off: break
        case .once: text += "r<=\(rules.rerollAtMost)"
        case .always: text += "rr<=\(rules.rerollAtMost)"
        }
        let explode = rules.compounds ? "!!" : "x"
        switch rules.explodeMode {
        case .off: break
        case .onMax: text += explode
        case .atLeast: text += "\(explode)>=\(rules.explodeAtLeast)"
        }
        if let counts { text += "cs\(faceSymbol(counts.comparison))\(counts.value)" }
        return text
    }

    /// Inside a dice term, "exactly" reads better as a single `=`.
    private static func faceSymbol(_ c: Comparison) -> String { c == .equal ? "=" : c.rawValue }

    /// Collects dice terms and their modifiers into one pool.
    private struct PoolBuilder {
        var dice: [DiceGroup] = []
        var rules = DiceRules()
        var counts: FaceTest?

        func groups() throws(ParseError) -> [DiceGroup] {
            guard !dice.isEmpty else { throw ParseError(message: "Add at least one die, like 1d20.") }
            return dice
        }

        /// Parses one term. Returns the value of a plain number, if the term was one.
        mutating func term(_ c: inout Cursor, sign: Int, allowConstant: Bool) throws(ParseError) -> Int? {
            var countParam: String?
            if c.take("(") {
                guard let name = c.identifier(), c.take(")") else {
                    throw ParseError(message: "Put a param name in the brackets, like (skill)d6.")
                }
                countParam = name
            }
            let count = countParam == nil ? c.number() : nil
            guard c.take("d") else {
                guard allowConstant else {
                    throw ParseError(message: "Pools hold dice only. Combine them with numbers in a reading, like total = roll + 2.")
                }
                guard let count, countParam == nil else {
                    throw c.current.map { c.unexpected($0) } ?? c.endOfText()
                }
                return sign * count
            }
            guard sign > 0 else { throw ParseError(message: "Dice can be added, not subtracted.") }

            let kind: DieKind
            if c.take("f") {
                kind = .fudge
            } else if c.take("%") {
                kind = .standard(100)
            } else if c.take("{") {
                var faces: [Int] = []
                repeat {
                    c.skipSpaces()
                    faces.append(try c.signedNumber())
                    c.skipSpaces()
                } while c.take(",")
                guard c.take("}"), faces.count >= 2 else {
                    throw ParseError(message: "List at least two faces, like d{0,1,1,2}.")
                }
                kind = .custom(faces)
            } else if let sides = c.number(), DieKind.sidesRange.contains(sides) {
                kind = .standard(sides)
            } else {
                throw ParseError(message: "Dice need 2 to 1000 sides, like d6 or d20.")
            }

            let n = count ?? 1
            let total = dice.reduce(0) { $0 + $1.count } + n
            guard total <= Mechanic.maxDice else {
                throw ParseError(message: "Use \(Mechanic.maxDice) dice or fewer.")
            }
            if countParam == nil, let i = dice.firstIndex(where: { $0.kind == kind && $0.countParam == nil }) {
                dice[i].count += n
            } else {
                dice.append(DiceGroup(kind: kind, count: countParam == nil ? n : 1, countParam: countParam))
                dice.sort { $0.kind < $1.kind }
            }
            try modifiers(&c)
            return nil
        }

        mutating func modifiers(_ c: inout Cursor) throws(ParseError) {
            while let ch = c.current {
                if c.take("kl") {
                    rules.keepMode = .lowest; rules.keepCount = c.number() ?? 1
                } else if c.take("kh") || c.take("k") {
                    rules.keepMode = .highest; rules.keepCount = c.number() ?? 1
                } else if c.take("dh") {
                    rules.keepMode = .dropHighest; rules.keepCount = c.number() ?? 1
                } else if c.take("dl") {
                    rules.keepMode = .dropLowest; rules.keepCount = c.number() ?? 1
                } else if c.take("rr") {
                    rules.rerollMode = .always
                    rules.rerollAtMost = try c.bound(upper: true) ?? 1
                } else if c.take("ro") || c.take("r") {
                    rules.rerollMode = .once
                    rules.rerollAtMost = try c.bound(upper: true) ?? 1
                } else if c.take("!!") || c.take("x") || c.take("!") {
                    rules.compounds = c.previous(2) == "!!"
                    if let t = try c.bound(upper: false) {
                        rules.explodeMode = .atLeast
                        rules.explodeAtLeast = t
                    } else {
                        rules.explodeMode = .onMax
                    }
                } else if c.take("cs") {
                    guard let test = c.faceTest() else {
                        throw ParseError(message: "Say which dice count, like cs>=5 or cs=1.")
                    }
                    counts = test
                } else if ch.isLetter || ch == "!" {
                    throw c.unexpected(ch)
                } else {
                    return
                }
            }
        }
    }

    // MARK: - Mechanics

    static func format(_ m: Mechanic) -> String {
        var sections: [[String]] = []
        sections.append(m.params.map { "param \($0.name) = \($0.value) in \($0.range.lowerBound)...\($0.range.upperBound)" })
        sections.append(m.pools.map { "\($0.name) = \(format($0.groups, $0.rules, counts: $0.counts))" })
        sections.append(m.readings.map { "\($0.name) = \(format($0.expr))" })
        sections.append(m.outcomes.map { "\($0.name): \($0.condition.map { format($0) } ?? "otherwise")" })
        return sections.filter { !$0.isEmpty }.map { $0.joined(separator: "\n") }.joined(separator: "\n\n")
    }

    static func format(_ e: Expr) -> String { format(e, parent: 0) }

    /// Precedence: + and − bind loosest, then ×, then unary minus. Brackets are
    /// added wherever leaving them out would parse into a different tree.
    private static func format(_ e: Expr, parent: Int, rightSide: Bool = false) -> String {
        switch e {
        case .number(let n): return "\(n)"
        case .name(let n): return n
        case let .pool(name, f):
            switch f {
            case .sum: return "sum(\(name))"
            case .highest(let n): return n == 1 ? "highest(\(name))" : "highest(\(name), \(n))"
            case .lowest(let n): return n == 1 ? "lowest(\(name))" : "lowest(\(name), \(n))"
            case .count(let t): return "count(\(name) \(t.comparison.rawValue) \(t.value))"
            case .width: return "width(\(name))"
            case .height: return "height(\(name))"
            }
        case let .binary(op, a, b):
            let level = op == .multiply ? 2 : 1
            let text = "\(format(a, parent: level)) \(op.rawValue) \(format(b, parent: level, rightSide: true))"
            return level < parent || (rightSide && level == parent) ? "(\(text))" : text
        case let .function(f, args):
            return "\(f.rawValue)(\(args.map { format($0) }.joined(separator: ", ")))"
        case .negate(let inner):
            return "-\(format(inner, parent: 3))"
        }
    }

    /// `and` binds tighter than `or`. Parsed conditions are always an `or` of
    /// `and`s, and the block editor only builds `and`s, so no brackets are needed.
    static func format(_ c: Condition) -> String {
        switch c {
        case let .compare(a, cmp, b): "\(format(a)) \(cmp.rawValue) \(format(b))"
        case let .and(a, b): "\(format(a)) and \(format(b))"
        case let .or(a, b): "\(format(a)) or \(format(b))"
        }
    }

    static func parseMechanic(_ text: String) throws(ParseError) -> Mechanic {
        let lines = text.components(separatedBy: .newlines).enumerated()
            .map { (number: $0.offset + 1, text: $0.element.trimmingCharacters(in: .whitespaces)) }
            .filter { !$0.text.isEmpty && !$0.text.hasPrefix("#") }
        guard !lines.isEmpty else { throw ParseError(message: "Describe a mechanic, like hope = 1d12.") }

        // A single line that isn't a statement is a quick roll.
        if lines.count == 1, statementKind(lines[0].text) == .quickRoll {
            do throws(ParseError) {
                return try parse(lines[0].text).mechanic
            } catch {
                throw ParseError(message: error.message, line: lines[0].number)
            }
        }

        var mechanic = Mechanic()
        for line in lines {
            do throws(ParseError) {
                try parseStatement(line.text, into: &mechanic)
            } catch {
                throw ParseError(message: error.message, line: line.number)
            }
        }
        guard !mechanic.pools.isEmpty else { throw ParseError(message: "Add a pool of dice, like roll = 2d6.") }
        return mechanic
    }

    private enum StatementKind { case param, assignment, outcome, quickRoll }

    private static func statementKind(_ line: String) -> StatementKind {
        if line.lowercased().hasPrefix("param ") { return .param }
        if let colon = line.firstIndex(of: ":"), !line[..<colon].contains(where: { "=<>".contains($0) }) {
            return .outcome
        }
        if let eq = line.firstIndex(of: "="), !line[..<eq].contains(where: { "<>!=".contains($0) }),
           line[line.index(after: eq)...].first != "=",
           line[..<eq].trimmingCharacters(in: .whitespaces).allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" }) {
            return .assignment
        }
        return .quickRoll
    }

    private static func parseStatement(_ line: String, into m: inout Mechanic) throws(ParseError) {
        switch statementKind(line) {
        case .param:
            var c = Cursor(String(line.dropFirst(6)))
            c.skipSpaces()
            let name = try c.newName(in: m)
            guard c.skipSpaces(), c.take("=") else { throw ParseError(message: "Give the param a value, like param skill = 3.") }
            c.skipSpaces()
            let value = try c.signedNumber()
            var range = (value - 10)...(value + 10)
            c.skipSpaces()
            if c.take("in") {
                c.skipSpaces()
                let low = try c.signedNumber()
                guard c.take("...") || c.take("..") else { throw ParseError(message: "Write a range like 1...10.") }
                let high = try c.signedNumber()
                guard low <= value, value <= high else {
                    throw ParseError(message: "The value has to sit inside its range.")
                }
                range = low...high
            }
            try c.end()
            m.params.append(.init(name: name, value: value, range: range))

        case .assignment:
            let eq = line.firstIndex(of: "=")!
            var nameCursor = Cursor(String(line[..<eq]))
            nameCursor.skipSpaces()
            let name = try nameCursor.newName(in: m)
            let rhs = String(line[line.index(after: eq)...])
            // Dice on the right make a pool; anything else is a reading.
            if rhs.lowercased().trimmingCharacters(in: .whitespaces).firstMatch(of: #/^(\d*|\(\w+\))d(\d|f|%|\{)/#) != nil {
                let pool = try parsePool(rhs, in: m)
                m.pools.append(.init(name: name, groups: pool.groups, rules: pool.rules, counts: pool.counts))
            } else {
                var c = Cursor(rhs)
                let expr = try c.expression(in: m)
                try c.end()
                m.readings.append(.init(name: name, expr: expr))
            }

        case .outcome:
            let colon = line.firstIndex(of: ":")!
            let name = line[..<colon].trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty else { throw ParseError(message: "Name the outcome before the colon.") }
            guard !m.outcomes.contains(where: { $0.name == name }) else {
                throw ParseError(message: "There’s already an outcome called “\(name)”.")
            }
            var c = Cursor(String(line[line.index(after: colon)...]))
            c.skipSpaces()
            if c.take("otherwise") {
                try c.end()
                m.outcomes.append(.init(name: name, condition: nil))
            } else {
                let condition = try c.condition(in: m)
                try c.end()
                m.outcomes.append(.init(name: name, condition: condition))
            }

        case .quickRoll:
            throw ParseError(message: "Start each line with a name, like roll = 2d6, or an outcome, like Hit: roll >= 7.")
        }
    }

    /// A pool is dice terms only, joined by +.
    private static func parsePool(_ text: String, in m: Mechanic) throws(ParseError) -> (groups: [DiceGroup], rules: DiceRules, counts: FaceTest?) {
        var c = Cursor(text)
        var pool = PoolBuilder()
        repeat {
            c.skipSpaces()
            _ = try pool.term(&c, sign: 1, allowConstant: false)
            c.skipSpaces()
        } while c.take("+")
        try c.end()
        for group in pool.dice {
            if let p = group.countParam, !m.params.contains(where: { $0.name == p }) {
                throw ParseError(message: "“\(p)” isn’t a param. Add it first, like param \(p) = 3.")
            }
        }
        return (pool.dice, pool.rules, pool.counts)
    }

    // MARK: - Names

    private static let reserved: Set<String> = ["param", "in", "and", "or", "otherwise", "sum", "highest",
                                                "lowest", "count", "width", "height", "min", "max", "abs"]

    /// Why `name` can't name a param, pool or reading, or nil if it can.
    static func nameProblem(_ name: String, in m: Mechanic, replacing old: String? = nil) -> String? {
        guard name.wholeMatch(of: #/[a-z_][a-z0-9_]*/#) != nil else {
            return "Names use lowercase letters, numbers and _, and start with a letter."
        }
        if reserved.contains(name) || name.wholeMatch(of: #/d(\d+|f|%)/#) != nil {
            return "“\(name)” is reserved. Pick another name."
        }
        if name != old && m.names.contains(name) { return "“\(name)” is already defined." }
        return nil
    }

    // MARK: - Cursor

    /// Walks through a line of text. Words are compared case-insensitively.
    private struct Cursor {
        let chars: [Character]
        var i = 0

        init(_ text: String) {
            chars = Array(text.lowercased()
                .replacingOccurrences(of: "≥", with: ">=")
                .replacingOccurrences(of: "≤", with: "<=")
                .replacingOccurrences(of: "≠", with: "!=")
                .replacingOccurrences(of: "×", with: "*")
                .replacingOccurrences(of: "−", with: "-")
                .replacingOccurrences(of: "…", with: "..."))
        }

        var current: Character? { i < chars.count ? chars[i] : nil }

        func previous(_ n: Int) -> String { String(chars[max(0, i - n)..<i]) }

        mutating func take(_ token: String) -> Bool {
            let t = Array(token)
            guard i + t.count <= chars.count, Array(chars[i..<i + t.count]) == t else { return false }
            i += t.count
            return true
        }

        @discardableResult
        mutating func skipSpaces() -> Bool {
            while current?.isWhitespace == true { i += 1 }
            return true
        }

        mutating func end() throws(ParseError) {
            skipSpaces()
            if let c = current { throw unexpected(c) }
        }

        mutating func number() -> Int? {
            let start = i
            while let c = current, c.isASCII, c.isNumber { i += 1 }
            guard i > start, i - start < 7 else { i = start; return nil }
            return Int(String(chars[start..<i]))
        }

        mutating func signedNumber() throws(ParseError) -> Int {
            let negative = take("-")
            guard let n = number() else { throw current.map { unexpected($0) } ?? endOfText() }
            return negative ? -n : n
        }

        mutating func identifier() -> String? {
            guard let c = current, c.isLetter || c == "_" else { return nil }
            let start = i
            while let c = current, c.isLetter || c.isNumber || c == "_" { i += 1 }
            return String(chars[start..<i])
        }

        mutating func newName(in m: Mechanic) throws(ParseError) -> String {
            guard let name = identifier() else { throw ParseError(message: "Names start with a letter, like hope or bonus_2.") }
            if let problem = Notation.nameProblem(name, in: m) { throw ParseError(message: problem) }
            return name
        }

        /// A comparison operator; `=` is accepted for `==`.
        mutating func comparison(allowSpaces: Bool = true) -> Comparison? {
            let start = i
            if allowSpaces { skipSpaces() }
            for op in [Comparison.atLeast, .atMost, .notEqual, .equal, .greater, .less] where take(op.rawValue) {
                if allowSpaces { skipSpaces() }
                return op
            }
            if take("=") {
                if allowSpaces { skipSpaces() }
                return .equal
            }
            i = start
            return nil
        }

        /// A face test after `cs`: a comparison and number, or a bare number meaning "or more".
        mutating func faceTest() -> FaceTest? {
            let start = i
            let op = comparison(allowSpaces: false) ?? .atLeast
            guard let value = number() else { i = start; return nil }
            return FaceTest(comparison: op, value: value)
        }

        /// A threshold for reroll (upper bound) or explode (lower bound), normalised to inclusive.
        mutating func bound(upper: Bool) throws(ParseError) -> Int? {
            let start = i
            let op = comparison(allowSpaces: false)
            guard let value = number() else { i = start; return nil }
            switch (op, upper) {
            case (nil, _), (.atMost?, true), (.atLeast?, false): return value
            case (.less?, true): return value - 1
            case (.greater?, false): return value + 1
            default: throw ParseError(message: upper ? "Use <= here, like r<=2." : "Use >= here, like x>=9.")
            }
        }

        // MARK: Expressions

        mutating func expression(in m: Mechanic) throws(ParseError) -> Expr {
            var e = try product(in: m)
            while true {
                skipSpaces()
                if take("+") { e = .binary(.add, e, try product(in: m)) }
                else if take("-") { e = .binary(.subtract, e, try product(in: m)) }
                else { return e }
            }
        }

        mutating func product(in m: Mechanic) throws(ParseError) -> Expr {
            var e = try unary(in: m)
            while true {
                skipSpaces()
                guard take("*") else { return e }
                e = .binary(.multiply, e, try unary(in: m))
            }
        }

        mutating func unary(in m: Mechanic) throws(ParseError) -> Expr {
            skipSpaces()
            if take("-") {
                if let n = number() { return .number(-n) }
                return .negate(try unary(in: m))
            }
            if take("(") {
                let e = try expression(in: m)
                skipSpaces()
                guard take(")") else { throw ParseError(message: "Close the bracket.") }
                return e
            }
            if let n = number() {
                if current == "d" { throw diceInReading() }
                return .number(n)
            }
            guard let name = identifier() else { throw current.map { unexpected($0) } ?? endOfText() }
            if name.wholeMatch(of: #/d(\d+|f|%)?/#) != nil { throw diceInReading() }

            skipSpaces()
            if take("(") { return try call(name, in: m) }
            guard m.names.contains(name) else {
                throw ParseError(message: "“\(name)” isn’t defined above this line.")
            }
            return .name(name)
        }

        mutating func call(_ name: String, in m: Mechanic) throws(ParseError) -> Expr {
            if let f = Expr.Function(rawValue: name) {
                var args: [Expr] = []
                repeat { args.append(try expression(in: m)); skipSpaces() } while take(",")
                guard take(")") else { throw ParseError(message: "Close the bracket after \(name)(…).") }
                guard f != .abs || args.count == 1 else { throw ParseError(message: "abs takes one number.") }
                return .function(f, args)
            }

            skipSpaces()
            guard let pool = identifier(), m.pools.contains(where: { $0.name == pool }) else {
                throw ParseError(message: "\(name)(…) reads a pool, like \(name)(hope).")
            }
            skipSpaces()
            let function: PoolFunction
            switch name {
            case "sum": function = .sum
            case "width": function = .width
            case "height": function = .height
            case "highest", "lowest":
                var n = 1
                if take(",") { skipSpaces(); n = number() ?? 1 }
                function = name == "highest" ? .highest(max(1, n)) : .lowest(max(1, n))
            case "count":
                guard let op = comparison(), let value = try? signedNumber() else {
                    throw ParseError(message: "Say which dice count, like count(\(pool) >= 5).")
                }
                function = .count(FaceTest(comparison: op, value: value))
            default:
                throw ParseError(message: "“\(name)” isn’t a function. Try sum, highest, lowest, count, width or height.")
            }
            skipSpaces()
            guard take(")") else { throw ParseError(message: "Close the bracket after \(name)(…).") }
            return .pool(pool, function)
        }

        mutating func condition(in m: Mechanic) throws(ParseError) -> Condition {
            var c = try conjunction(in: m)
            while skipSpaces(), takeWord("or") { c = .or(c, try conjunction(in: m)) }
            return c
        }

        mutating func conjunction(in m: Mechanic) throws(ParseError) -> Condition {
            var c = try comparisonClause(in: m)
            while skipSpaces(), takeWord("and") { c = .and(c, try comparisonClause(in: m)) }
            return c
        }

        mutating func comparisonClause(in m: Mechanic) throws(ParseError) -> Condition {
            let left = try expression(in: m)
            guard let op = comparison() else {
                throw ParseError(message: "Compare two things, like total >= 10.")
            }
            return .compare(left, op, try expression(in: m))
        }

        /// Takes a keyword only when it stands alone, so `order` isn't read as `or`.
        mutating func takeWord(_ word: String) -> Bool {
            let start = i
            guard take(word) else { return false }
            if let c = current, c.isLetter || c.isNumber || c == "_" { i = start; return false }
            return true
        }

        func diceInReading() -> ParseError {
            ParseError(message: "Give dice their own line, like roll = 2d6, then use roll here.")
        }

        func unexpected(_ c: Character) -> ParseError {
            ParseError(message: "“\(c)” isn’t expected here.")
        }

        func endOfText() -> ParseError {
            ParseError(message: "The line ends too early.")
        }
    }
}
