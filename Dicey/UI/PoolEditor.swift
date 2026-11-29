//
//  PoolEditor.swift
//  Dicey
//
//  Builds a roll: type notation, tap dice into the pool, and set the rules.
//  Used by the Roll screen and by both sides of Versus.
//

import SwiftUI

struct PoolEditor: View {
    @Binding var config: RollConfig
    var tint = Theme.cyan
    var showsGoal = true

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            PoolBuilder(config: $config, tint: tint)
            RulesList(config: $config, tint: tint, showsGoal: showsGoal)
        }
    }
}

/// Notation, tray and pool: everything that decides which dice are rolled.
struct PoolBuilder: View {
    @Binding var config: RollConfig
    var tint = Theme.cyan

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            NotationField(config: $config, tint: tint)
                .coachMark(.notationField)
            DiceTray(groups: $config.groups, tint: tint)
                .coachMark(.diceTray)
            PoolChips(groups: $config.groups, tint: tint)
        }
    }
}

// MARK: - Notation

struct NotationField: View {
    @Binding var config: RollConfig
    var tint: Color

    @State private var text = ""
    @State private var error: String?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            TextField("Type a roll, like 4d6kh3+2", text: $text)
                .font(.system(.title3, weight: .semibold))
                .foregroundStyle(Theme.moon)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.asciiCapable)
                .submitLabel(.done)
                .focused($focused)
                .onSubmit(apply)
                .padding(.horizontal, 14)
                .frame(minHeight: 50)
                .background(Theme.dusk, in: RoundedRectangle(cornerRadius: 14))
                .overlay {
                    RoundedRectangle(cornerRadius: 14)
                        .stroke(error != nil ? Theme.rose : focused ? tint : Theme.haze, lineWidth: 1.5)
                }
                .accessibilityLabel("Dice notation")

            if let error {
                Label(error, systemImage: "exclamationmark.circle")
                    .font(.footnote)
                    .foregroundStyle(Theme.rose)
            }
        }
        .onAppear { text = Notation.format(config) }
        // Follow changes made with the buttons, but never overwrite what's being typed.
        .onChange(of: config) {
            guard !focused else { return }
            text = Notation.format(config)
            error = nil
        }
        .onChange(of: focused) { if !focused { apply() } }
    }

    private func apply() {
        guard text != Notation.format(config) else { error = nil; return }
        do {
            config = try Notation.parse(text)
            error = nil
        } catch {
            self.error = error.message
        }
    }
}

// MARK: - Tray

/// Tap a die to add it. The last button adds any other size, or a die with custom faces.
struct DiceTray: View {
    @Binding var groups: [DiceGroup]
    var tint: Color
    var allowsCustomFaces = false
    @State private var asking: Request?
    @State private var input = ""

    private enum Request { case sides, faces }

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 10) {
                ForEach(DieKind.tray, id: \.self) { kind in
                    Button { add(kind) } label: { DieGlyph(kind: kind, color: tint) }
                        .accessibilityLabel("Add \(kind.label)")
                }
                Menu {
                    ForEach([2, 3, 30], id: \.self) { sides in
                        Button("d\(sides)") { add(.standard(sides)) }
                    }
                    Button("Other size…") { asking = .sides }
                    if allowsCustomFaces { Button("Custom faces…") { asking = .faces } }
                } label: {
                    DieGlyph(kind: .standard(0), text: "dN", color: tint)
                }
                .accessibilityLabel("Add another kind of die")
            }
            .padding(.vertical, 2)
        }
        .scrollIndicators(.hidden)
        .sensoryFeedback(.selection, trigger: groups.diceCount)
        .alert(asking == .faces ? "Add a custom die" : "Add a die",
               isPresented: Binding { asking != nil } set: { if !$0 { asking = nil } }) {
            TextField(asking == .faces ? "Faces, like 0,0,1,1,2,3" : "Number of sides", text: $input)
                .keyboardType(asking == .faces ? .numbersAndPunctuation : .numberPad)
            Button("Add") {
                if asking == .faces {
                    let faces = input.split(separator: ",").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
                    if faces.count >= 2 { add(.custom(faces)) }
                } else if let sides = Int(input), DieKind.sidesRange.contains(sides) {
                    add(.standard(sides))
                }
                input = ""
            }
            Button("Cancel", role: .cancel) { input = "" }
        } message: {
            Text(asking == .faces ? "List each face, separated by commas. Repeat a number to make it more likely."
                                  : "Choose 2 to 1000 sides.")
        }
    }

    private func add(_ kind: DieKind) {
        withAnimation(.snappy) { groups.add(kind) }
    }
}

// MARK: - Pool

struct PoolChips: View {
    @Binding var groups: [DiceGroup]
    var tint: Color
    /// Params a group's count can come from (mechanics only).
    var params: [String] = []

    var body: some View {
        if groups.isEmpty {
            Text("Tap a die to add it to the pool.")
                .foregroundStyle(Theme.mist)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        } else {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 8)], spacing: 8) {
                ForEach(groups.indices, id: \.self) { i in chip(i) }
            }
        }
    }

    private func chip(_ i: Int) -> some View {
        let group = groups[i]
        return HStack(spacing: 6) {
            Button { withAnimation(.snappy) { groups.removeDie(at: i) } } label: {
                Image(systemName: "minus").frame(width: 32, height: 32)
            }
            .accessibilityLabel("Remove a \(group.kind.label)")

            DieGlyph(kind: group.kind, text: group.kind.shortLabel, color: tint, filled: true, size: 30)
            count(i)
                .font(.system(.body, weight: .bold).monospacedDigit())
                .foregroundStyle(Theme.moon)
                .frame(maxWidth: .infinity)

            Button { withAnimation(.snappy) { groups[i].count += 1 } } label: {
                Image(systemName: "plus").frame(width: 32, height: 32)
            }
            .disabled(group.countParam != nil || groups.diceCount >= Mechanic.maxDice)
            .accessibilityLabel("Add a \(group.kind.label)")
        }
        .font(.system(.footnote, weight: .bold))
        .foregroundStyle(tint)
        .padding(4)
        .background(Theme.dusk, in: Capsule())
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(group.countParam ?? "\(group.count)") \(group.kind.label)")
    }

    /// The count, which in a mechanic can be switched to come from a param.
    @ViewBuilder
    private func count(_ i: Int) -> some View {
        let label = groups[i].countParam.map { "× \($0)" } ?? "× \(groups[i].count)"
        if params.isEmpty {
            Text(label).contentTransition(.numericText(value: Double(groups[i].count)))
        } else {
            Menu {
                Picker("Count", selection: $groups[i].countParam) {
                    Text("A fixed number").tag(String?.none)
                    ForEach(params, id: \.self) { Text("The param “\($0)”").tag(String?.some($0)) }
                }
            } label: {
                Text(label).lineLimit(1).minimumScaleFactor(0.6)
            }
        }
    }
}

// MARK: - Rules

struct RulesList: View {
    @Binding var config: RollConfig
    var tint: Color
    var showsGoal: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionTitle(text: "Rules")

            SettingRow(title: "Modifier", detail: config.countsSuccesses ? "Added to the count" : nil) {
                NumberStepper(value: $config.modifier, range: -999...999,
                              format: { $0 > 0 ? "+\($0)" : "\($0)" }, tint: tint)
            }

            DiceRulesRows(rules: $config.rules, groups: config.groups, counts: counting, tint: tint)

            if showsGoal {
                SettingRow(title: "Goal") {
                    HStack(spacing: 6) {
                        OptionPicker(selection: goalBinding, options: [nil] + Comparison.allCases,
                                     title: { $0?.title ?? "None" }, tint: tint)
                        if config.hasGoal {
                            NumberStepper(value: $config.goalTarget, range: -999...9999, tint: tint)
                        }
                    }
                }
                .coachMark(.goalRow)
            }
        }
    }

    /// The goal picker offers "None" alongside the comparisons.
    private var goalBinding: Binding<Comparison?> {
        Binding {
            config.hasGoal ? config.goalComparison : nil
        } set: {
            config.hasGoal = $0 != nil
            if let comparison = $0 { config.goalComparison = comparison }
        }
    }

    private var counting: Binding<FaceTest?> {
        Binding {
            config.countsSuccesses ? config.success : nil
        } set: {
            config.countsSuccesses = $0 != nil
            if let test = $0 { config.success = test }
        }
    }
}

/// Keep, reroll, explode and counting: the rules every pool of dice can have.
/// Shared by quick rolls and mechanic pools.
struct DiceRulesRows: View {
    @Binding var rules: DiceRules
    let groups: [DiceGroup]
    /// nil means the pool is summed; otherwise these dice are counted.
    @Binding var counts: FaceTest?
    var tint: Color

    /// Param-sized pools can't know their size, so keep counts get a generous range.
    private var maxDice: Int {
        groups.contains { $0.countParam != nil } ? Mechanic.maxDice : max(1, groups.diceCount)
    }

    var body: some View {
        SettingRow(title: "Keep") {
            HStack(spacing: 6) {
                OptionPicker(selection: $rules.keepMode, options: KeepMode.allCases, title: \.rawValue, tint: tint)
                if rules.keepMode != .all {
                    NumberStepper(value: $rules.keepCount, range: 1...maxDice, tint: tint)
                }
            }
        }
        .coachMark(.keepRow)

        SettingRow(title: "Reroll", detail: rules.rerollMode == .off ? nil
                   : "Rolls of \(rules.rerollAtMost) or less") {
            HStack(spacing: 6) {
                OptionPicker(selection: $rules.rerollMode, options: RerollMode.allCases, title: \.rawValue, tint: tint)
                if rules.rerollMode != .off {
                    NumberStepper(value: $rules.rerollAtMost, range: -1...999, format: { "≤\($0)" }, tint: tint)
                }
            }
        }

        if groups.contains(where: { $0.kind.canExplode }) {
            SettingRow(title: "Explode", detail: rules.explodeMode == .off ? nil : rules.compounds
                       ? "Roll again and add to the same die, up to \(DiceRules.maxExplosions) times"
                       : "Each explosion adds a die, up to \(DiceRules.maxExplosions) times") {
                HStack(spacing: 6) {
                    OptionPicker(selection: $rules.explodeMode, options: ExplodeMode.allCases, title: \.rawValue, tint: tint)
                    if rules.explodeMode == .atLeast {
                        NumberStepper(value: $rules.explodeAtLeast, range: 2...999, format: { "≥\($0)" }, tint: tint)
                    }
                    if rules.explodeMode != .off {
                        OptionPicker(selection: $rules.compounds, options: [false, true],
                                     title: { $0 ? "Add to die" : "Extra dice" }, tint: tint)
                    }
                }
            }
            .coachMark(.explodeRow)
        }

        SettingRow(title: "Read as", detail: counts.map { "Counts dice showing \($0.comparison.phrase($0.value))" }) {
            HStack(spacing: 6) {
                OptionPicker(selection: countsBinding, options: [false, true],
                             title: { $0 ? "Count dice" : "Sum of dice" }, tint: tint)
                if let test = counts {
                    OptionPicker(selection: Binding { test.comparison } set: { counts?.comparison = $0 },
                                 options: Comparison.allCases, title: \.title, tint: tint)
                    NumberStepper(value: Binding { test.value } set: { counts?.value = $0 },
                                  range: -99...999, tint: tint)
                }
            }
        }
        .coachMark(.readAsRow)
    }

    private var countsBinding: Binding<Bool> {
        Binding { counts != nil } set: { counts = $0 ? (counts ?? FaceTest()) : nil }
    }
}
