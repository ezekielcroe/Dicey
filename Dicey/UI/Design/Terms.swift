//
//  Terms.swift
//  Dicey
//
//  The block editor shows a reading like `hope + fear - 2` as a row of term
//  chips. Anything it can't split that way (×, min/max, `or` in a condition)
//  is shown as text, with a link to edit it in the text view.
//

import SwiftUI

/// One term of a sum: a number, a name, or a pool function, added or taken away.
struct Term: Hashable {
    var negative = false
    var atom: Expr

    var negated: Term { Term(negative: !negative, atom: atom) }
}

extension Expr {
    /// The expression as a flat sum of terms, or nil if it isn't one.
    var terms: [Term]? {
        switch self {
        case .number(let n) where n < 0: [Term(negative: true, atom: .number(-n))]
        case .number, .name, .pool: [Term(atom: self)]
        case let .binary(.add, a, b): a.terms.flatMap { x in b.terms.map { x + $0 } }
        case let .binary(.subtract, a, b): a.terms.flatMap { x in b.terms.map { x + $0.map(\.negated) } }
        case .negate(let e): e.terms?.map(\.negated)
        default: nil
        }
    }

    init(terms: [Term]) {
        guard let first = terms.first else { self = .number(0); return }
        func signed(_ t: Term) -> Expr {
            guard t.negative else { return t.atom }
            if case .number(let n) = t.atom { return .number(-n) }
            return .negate(t.atom)
        }
        self = terms.dropFirst().reduce(signed(first)) { sum, t in
            .binary(t.negative ? .subtract : .add, sum, t.atom)
        }
    }
}

extension Condition {
    /// The condition as clauses joined by `and`, or nil if it uses `or`.
    var clauses: [(left: Expr, comparison: Comparison, right: Expr)]? {
        switch self {
        case let .compare(a, c, b): [(a, c, b)]
        case let .and(a, b): a.clauses.flatMap { x in b.clauses.map { x + $0 } }
        case .or: nil
        }
    }

    init?(clauses: [(left: Expr, comparison: Comparison, right: Expr)]) {
        guard let first = clauses.first else { return nil }
        self = clauses.dropFirst().reduce(.compare(first.left, first.comparison, first.right)) {
            .and($0, .compare($1.left, $1.comparison, $1.right))
        }
    }
}

/// What a term can refer to at one point in a mechanic.
struct TermSources {
    var params: [String]
    var pools: [Mechanic.Pool]
    var readings: [String]

    /// Everything defined in the mechanic, for outcomes.
    init(_ m: Mechanic) {
        self.init(params: m.params.map(\.name), pools: m.pools, readings: m.readings.map(\.name))
    }

    init(params: [String], pools: [Mechanic.Pool], readings: [String]) {
        self.params = params
        self.pools = pools
        self.readings = readings
    }

    /// The first thing worth pointing at, for new terms and clauses.
    var suggestion: Expr {
        if let r = readings.last { return .name(r) }
        if let p = pools.first { return .name(p.name) }
        return .number(0)
    }
}

// MARK: - Views

/// A sum of terms as chips, with a button to add another.
struct TermsEditor: View {
    @Binding var expr: Expr
    let sources: TermSources
    var tint = Theme.amber
    let editAsText: () -> Void

    var body: some View {
        if let terms = expr.terms {
            FlowLayout(spacing: 6) {
                ForEach(terms.indices, id: \.self) { i in
                    if i > 0 || terms[i].negative {
                        Button(terms[i].negative ? "−" : "+") { update(terms) { $0[i].negative.toggle() } }
                            .font(.system(.body, weight: .bold))
                            .foregroundStyle(Theme.mist)
                            .frame(minWidth: 28, minHeight: 36)
                            .accessibilityLabel(terms[i].negative ? "Minus; switch to plus" : "Plus; switch to minus")
                    }
                    AtomChip(atom: Binding { terms[i].atom } set: { a in update(terms) { $0[i].atom = a } },
                             sources: sources, tint: tint,
                             remove: terms.count > 1 ? { update(terms) { $0.remove(at: i) } } : nil)
                }
                Menu {
                    AtomMenu(sources: sources) { a in update(terms) { $0.append(Term(atom: a)) } }
                } label: {
                    Image(systemName: "plus")
                        .font(.system(.caption, weight: .bold))
                        .frame(width: 28, height: 36)
                }
                .foregroundStyle(Theme.mist)
                .accessibilityLabel("Add a term")
            }
        } else {
            CodeOnly(text: Notation.format(expr), editAsText: editAsText)
        }
    }

    private func update(_ terms: [Term], _ change: (inout [Term]) -> Void) {
        var t = terms
        change(&t)
        expr = Expr(terms: t)
    }
}

/// One term: tap to change what it refers to; numbers and counts adjust in place.
struct AtomChip: View {
    @Binding var atom: Expr
    let sources: TermSources
    var tint: Color
    var remove: (() -> Void)?

    var body: some View {
        HStack(spacing: 4) {
            Menu {
                AtomMenu(sources: sources) { atom = $0 }
                if let remove {
                    Divider()
                    Button("Remove", systemImage: "trash", role: .destructive, action: remove)
                }
            } label: {
                Text(title)
                    .font(.system(.body, weight: .semibold))
                    .lineLimit(1)
            }
            adjuster
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 10)
        .frame(minHeight: 36)
        .background(Theme.night, in: Capsule())
    }

    private var title: String {
        switch atom {
        case .number: "Number"
        case .pool(let p, .count(let t)): "count(\(p) \(t.comparison.rawValue)"
        case .pool(let p, .highest(let n)) where n > 1: "highest(\(p),"
        case .pool(let p, .lowest(let n)) where n > 1: "lowest(\(p),"
        default: Notation.format(atom)
        }
    }

    /// In-place controls for the number inside a term.
    @ViewBuilder
    private var adjuster: some View {
        switch atom {
        case .number(let n):
            NumberStepper(value: Binding { n } set: { atom = .number($0) }, range: -999...9999, tint: tint)
        case let .pool(p, .count(t)):
            NumberStepper(value: Binding { t.value } set: { atom = .pool(p, .count(FaceTest(comparison: t.comparison, value: $0))) },
                          range: -99...999, format: { "\($0))" }, tint: tint)
        case let .pool(p, .highest(n)) where n > 1:
            NumberStepper(value: Binding { n } set: { atom = .pool(p, .highest(max(1, $0))) }, range: 1...99,
                          format: { "\($0))" }, tint: tint)
        case let .pool(p, .lowest(n)) where n > 1:
            NumberStepper(value: Binding { n } set: { atom = .pool(p, .lowest(max(1, $0))) }, range: 1...99,
                          format: { "\($0))" }, tint: tint)
        default:
            EmptyView()
        }
    }
}

/// The menu of everything a term can refer to.
struct AtomMenu: View {
    let sources: TermSources
    let choose: (Expr) -> Void

    var body: some View {
        Button("A number", systemImage: "number") { choose(.number(0)) }
        if !sources.params.isEmpty {
            Section("Params") {
                ForEach(sources.params, id: \.self) { p in Button(p) { choose(.name(p)) } }
            }
        }
        if !sources.pools.isEmpty {
            Section("Pools") {
                ForEach(sources.pools, id: \.name) { pool in
                    Menu(pool.name) {
                        Button(pool.counts == nil ? "Sum of the dice" : "Count, as set on the pool") { choose(.name(pool.name)) }
                        Button("Highest die") { choose(.pool(pool.name, .highest(1))) }
                        Button("Highest few, added") { choose(.pool(pool.name, .highest(2))) }
                        Button("Lowest die") { choose(.pool(pool.name, .lowest(1))) }
                        Button("Lowest few, added") { choose(.pool(pool.name, .lowest(2))) }
                        Menu("Count dice showing…") {
                            ForEach(Comparison.allCases, id: \.self) { c in
                                Button(c.title) { choose(.pool(pool.name, .count(FaceTest(comparison: c, value: 6)))) }
                            }
                        }
                        Button("Size of the largest matching set") { choose(.pool(pool.name, .width)) }
                        Button("Face of the largest matching set") { choose(.pool(pool.name, .height)) }
                    }
                }
            }
        }
        if !sources.readings.isEmpty {
            Section("Readings") {
                ForEach(sources.readings, id: \.self) { r in Button(r) { choose(.name(r)) } }
            }
        }
    }
}

/// Shown where the blocks can't represent something; the text view can.
struct CodeOnly: View {
    let text: String
    let editAsText: () -> Void

    var body: some View {
        HStack {
            Text(text)
                .font(.system(.body, design: .monospaced))
                .foregroundStyle(Theme.moon)
            Spacer(minLength: 8)
            Button("Edit as text", action: editAsText)
                .font(.footnote.bold())
                .foregroundStyle(Theme.cyan)
        }
    }
}
