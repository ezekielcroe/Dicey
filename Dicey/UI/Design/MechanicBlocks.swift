//
//  MechanicBlocks.swift
//  Dicey
//
//  The block view of a mechanic: one section per layer, one block per item.
//  Each layer has its own colour, so the pipeline reads at a glance:
//  params (violet) → pools (cyan) → readings (amber) → outcomes (mint).
//

import SwiftUI

struct MechanicBlocks: View {
    @Binding var mechanic: Mechanic
    let editAsText: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            layer("Params", "Numbers you vary, like a bonus or a difficulty.", Theme.violet, add: addParam) {
                ForEach(mechanic.params.indices, id: \.self) { i in
                    // Deleting animates; skip the frame where the index is already gone.
                    if i < mechanic.params.count { ParamBlock(mechanic: $mechanic, index: i) }
                }
            }
            layer("Dice pools", "Named groups of dice and their rules.", Theme.cyan, mark: .poolsLayer, add: addPool) {
                ForEach(mechanic.pools.indices, id: \.self) { i in
                    if i < mechanic.pools.count { PoolBlock(mechanic: $mechanic, index: i) }
                }
            }
            layer("Readings", "Numbers read from the dice. The one named result, or else the last, is charted.",
                  Theme.amber, add: addReading) {
                ForEach(mechanic.readings.indices, id: \.self) { i in
                    if i < mechanic.readings.count { ReadingBlock(mechanic: $mechanic, index: i, editAsText: editAsText) }
                }
            }
            layer("Outcomes", "Checked from the top; the first that matches is the outcome.", Theme.mint,
                  mark: .outcomesLayer, add: addOutcome) {
                ForEach(mechanic.outcomes.indices, id: \.self) { i in
                    if i < mechanic.outcomes.count { OutcomeBlock(mechanic: $mechanic, index: i, editAsText: editAsText) }
                }
            }
        }
    }

    private func layer(_ title: String, _ help: String, _ tint: Color, mark: CoachMark? = nil,
                       add: @escaping () -> Void, @ViewBuilder blocks: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.section).foregroundStyle(tint)
                    Text(help).font(.footnote).foregroundStyle(Theme.mist)
                }
                Spacer()
                Button("Add", systemImage: "plus", action: { withAnimation(.snappy) { add() } })
                    .labelStyle(.iconOnly)
                    .font(.system(.body, weight: .bold))
                    .frame(width: 44, height: 44)
                    .foregroundStyle(tint)
                    .accessibilityLabel("Add to \(title.lowercased())")
            }
            blocks()
        }
        .modifier(OptionalCoachMark(mark: mark))
    }

    private func addParam() {
        mechanic.params.append(.init(name: mechanic.freshName("bonus"), value: 0, range: -5...10))
    }

    private func addPool() {
        mechanic.pools.append(.init(name: mechanic.freshName("pool"), groups: [DiceGroup(kind: .standard(6), count: 2)]))
    }

    private func addReading() {
        let base = TermSources(mechanic).suggestion
        mechanic.readings.append(.init(name: mechanic.freshName("total"), expr: base))
    }

    private func addOutcome() {
        let name = (1...).lazy.map { "Outcome \($0)" }.first { n in !mechanic.outcomes.contains { $0.name == n } }!
        // A new outcome goes above a trailing "otherwise", which must stay last to be reachable.
        let index = mechanic.outcomes.last?.condition == nil ? max(0, mechanic.outcomes.count - 1) : mechanic.outcomes.count
        let clause = (TermSources(mechanic).suggestion, Comparison.atLeast, Expr.number(10))
        mechanic.outcomes.insert(.init(name: name, condition: Condition(clauses: [clause])), at: index)
    }
}

// MARK: - Blocks

/// The card every block sits on, marked with its layer's colour.
private struct Block<Content: View>: View {
    let tint: Color
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) { content }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.dusk, in: RoundedRectangle(cornerRadius: 16))
            .overlay(alignment: .leading) {
                UnevenRoundedRectangle(topLeadingRadius: 16, bottomLeadingRadius: 16)
                    .fill(tint)
                    .frame(width: 4)
            }
    }
}

private struct ParamBlock: View {
    @Binding var mechanic: Mechanic
    let index: Int

    var body: some View {
        let param = mechanic.params[index]
        Block(tint: Theme.violet) {
            HStack {
                NameField(mechanic: $mechanic, name: param.name, tint: Theme.violet)
                Spacer()
                DeleteButton { mechanic.params.remove(at: index) }
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) { value; range }
                VStack(alignment: .leading, spacing: 8) { value; range }
            }
        }
    }

    private var value: some View {
        let range = mechanic.params[index].range
        return labeled("Value") {
            NumberStepper(value: $mechanic.params[index].value, range: range, tint: Theme.violet)
        }
    }

    private var range: some View {
        let p = mechanic.params[index]
        return labeled("Range") {
            HStack(spacing: 2) {
                NumberStepper(value: Binding { p.range.lowerBound } set: { mechanic.params[index].range = $0...p.range.upperBound },
                              range: min(-999, p.value)...p.value, tint: Theme.violet)
                Text("to").foregroundStyle(Theme.mist)
                NumberStepper(value: Binding { p.range.upperBound } set: { mechanic.params[index].range = p.range.lowerBound...$0 },
                              range: p.value...max(9999, p.value), tint: Theme.violet)
            }
        }
    }

    private func labeled(_ label: String, @ViewBuilder _ control: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption).foregroundStyle(Theme.mist)
            control()
        }
    }
}

private struct PoolBlock: View {
    @Binding var mechanic: Mechanic
    let index: Int

    var body: some View {
        Block(tint: Theme.cyan) {
            HStack {
                NameField(mechanic: $mechanic, name: mechanic.pools[index].name, tint: Theme.cyan)
                Text(Notation.format(mechanic.pools[index].groups, mechanic.pools[index].rules,
                                     counts: mechanic.pools[index].counts))
                    .font(.system(.footnote, design: .monospaced))
                    .foregroundStyle(Theme.mist)
                    .lineLimit(1)
                Spacer()
                DeleteButton { mechanic.pools.remove(at: index) }
            }
            DiceTray(groups: $mechanic.pools[index].groups, tint: Theme.cyan, allowsCustomFaces: true)
            PoolChips(groups: $mechanic.pools[index].groups, tint: Theme.cyan, params: mechanic.params.map(\.name))
            VStack(spacing: 0) {
                DiceRulesRows(rules: $mechanic.pools[index].rules, groups: mechanic.pools[index].groups,
                              counts: $mechanic.pools[index].counts, tint: Theme.cyan)
            }
        }
    }
}

private struct ReadingBlock: View {
    @Binding var mechanic: Mechanic
    let index: Int
    let editAsText: () -> Void

    var body: some View {
        let reading = mechanic.readings[index]
        let isResult = mechanic.resultExpr == .name(reading.name)
        Block(tint: Theme.amber) {
            HStack {
                NameField(mechanic: $mechanic, name: reading.name, tint: Theme.amber)
                Text("=").foregroundStyle(Theme.mist)
                if isResult {
                    Text("Charted").font(.caption.bold()).foregroundStyle(Theme.night)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Theme.amber, in: Capsule())
                }
                Spacer()
                DeleteButton { mechanic.readings.remove(at: index) }
            }
            TermsEditor(expr: $mechanic.readings[index].expr,
                        sources: TermSources(params: mechanic.params.map(\.name), pools: mechanic.pools,
                                             readings: mechanic.readings[..<index].map(\.name)),
                        tint: Theme.amber, editAsText: editAsText)
        }
    }
}

private struct OutcomeBlock: View {
    @Binding var mechanic: Mechanic
    let index: Int
    let editAsText: () -> Void

    var body: some View {
        let outcome = mechanic.outcomes[index]
        Block(tint: Theme.mint) {
            HStack {
                OutcomeNameField(mechanic: $mechanic, index: index)
                Spacer()
                Button("Move up", systemImage: "arrow.up") { move(-1) }
                    .disabled(index == 0)
                Button("Move down", systemImage: "arrow.down") { move(1) }
                    .disabled(index == mechanic.outcomes.count - 1)
                DeleteButton { mechanic.outcomes.remove(at: index) }
            }
            .labelStyle(.iconOnly)
            .foregroundStyle(Theme.mint)

            if outcome.condition == nil {
                HStack {
                    Text("Otherwise: whenever nothing above matches.").foregroundStyle(Theme.mist)
                    Spacer()
                    Button("Add a condition") {
                        mechanic.outcomes[index].condition = Condition(clauses: [(TermSources(mechanic).suggestion, .atLeast, .number(10))])
                    }
                    .font(.footnote.bold())
                    .foregroundStyle(Theme.mint)
                }
            } else if let clauses = outcome.condition?.clauses {
                ForEach(clauses.indices, id: \.self) { i in
                    if i > 0 { Text("and").font(.footnote.bold()).foregroundStyle(Theme.mist) }
                    clause(clauses, i)
                }
                HStack(spacing: 16) {
                    Button("And…") {
                        set(clauses + [(TermSources(mechanic).suggestion, .atLeast, .number(10))])
                    }
                    Button("Make it otherwise") { mechanic.outcomes[index].condition = nil }
                }
                .font(.footnote.bold())
                .foregroundStyle(Theme.mint)
            } else {
                CodeOnly(text: Notation.format(outcome.condition!), editAsText: editAsText)
            }
        }
    }

    private func clause(_ clauses: [(left: Expr, comparison: Comparison, right: Expr)], _ i: Int) -> some View {
        let sources = TermSources(mechanic)
        return FlowLayout(spacing: 8) {
            TermsEditor(expr: Binding { clauses[i].left } set: { var c = clauses; c[i].left = $0; set(c) },
                        sources: sources, tint: Theme.mint, editAsText: editAsText)
            OptionPicker(selection: Binding { clauses[i].comparison } set: { var c = clauses; c[i].comparison = $0; set(c) },
                         options: Comparison.allCases, title: \.title, tint: Theme.mint)
            TermsEditor(expr: Binding { clauses[i].right } set: { var c = clauses; c[i].right = $0; set(c) },
                        sources: sources, tint: Theme.mint, editAsText: editAsText)
            if clauses.count > 1 {
                DeleteButton { var c = clauses; c.remove(at: i); set(c) }
            }
        }
    }

    private func set(_ clauses: [(left: Expr, comparison: Comparison, right: Expr)]) {
        mechanic.outcomes[index].condition = Condition(clauses: clauses)
    }

    private func move(_ offset: Int) {
        withAnimation(.snappy) { mechanic.outcomes.swapAt(index, index + offset) }
    }
}

// MARK: - Small controls

/// A name for a param, pool or reading. Renaming updates every use; names
/// that would clash or break the text form are refused with a reason.
private struct NameField: View {
    @Binding var mechanic: Mechanic
    let name: String
    let tint: Color
    @State private var draft = ""
    @State private var problem: String?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            TextField("Name", text: $draft)
                .font(.system(.headline, design: .monospaced))
                .foregroundStyle(tint)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($focused)
                .onSubmit(commit)
                .fixedSize()
                .accessibilityLabel("Name")
            if let problem {
                Text(problem).font(.caption).foregroundStyle(Theme.rose)
            }
        }
        .onAppear { draft = name }
        .onChange(of: name) { draft = name }
        .onChange(of: focused) { if !focused { commit() } }
    }

    private func commit() {
        let new = draft.trimmingCharacters(in: .whitespaces).lowercased()
        guard new != name else { problem = nil; return }
        if let issue = Notation.nameProblem(new, in: mechanic, replacing: name) {
            problem = issue
            draft = name
        } else {
            problem = nil
            mechanic.rename(name, to: new)
        }
    }
}

/// Outcome names are free text, but they must be unique and can't contain a colon.
private struct OutcomeNameField: View {
    @Binding var mechanic: Mechanic
    let index: Int
    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField("Outcome", text: $draft)
            .font(.headline)
            .foregroundStyle(Theme.mint)
            .focused($focused)
            .onSubmit(commit)
            .onAppear { draft = mechanic.outcomes[index].name }
            .onChange(of: mechanic.outcomes[index].name) { draft = mechanic.outcomes[index].name }
            .onChange(of: focused) { if !focused { commit() } }
            .accessibilityLabel("Outcome name")
    }

    private func commit() {
        let new = draft.replacingOccurrences(of: ":", with: "").trimmingCharacters(in: .whitespaces)
        if new.isEmpty || mechanic.outcomes.enumerated().contains(where: { $0.offset != index && $0.element.name == new }) {
            draft = mechanic.outcomes[index].name
        } else {
            mechanic.outcomes[index].name = new
        }
    }
}

private struct DeleteButton: View {
    let action: () -> Void

    var body: some View {
        Button("Delete", systemImage: "trash", role: .destructive) { withAnimation(.snappy) { action() } }
            .labelStyle(.iconOnly)
            .foregroundStyle(Theme.rose.opacity(0.8))
            .frame(minWidth: 36, minHeight: 36)
    }
}

/// `coachMark` for layers that may or may not be a lesson target.
private struct OptionalCoachMark: ViewModifier {
    let mark: CoachMark?
    func body(content: Content) -> some View {
        if let mark { content.coachMark(mark) } else { content }
    }
}
