//
//  RollScreen.swift
//  Dicey
//
//  Build a roll, read its odds, roll it. In a narrow window everything is one
//  column; wide windows (iPad, the iPhone Duo's inner screen) put the builder
//  beside the analysis.
//

import SwiftUI

struct RollScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.horizontalSizeClass) private var sizeClass

    @State private var distribution: Distribution?
    @State private var showingPresets = false
    @State private var saving = false
    @State private var saveName = ""

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            Group {
                if sizeClass == .regular {
                    HStack(alignment: .top, spacing: 0) {
                        CoachScrollView {
                            VStack(spacing: 24) {
                                PoolBuilder(config: $model.roll)
                                RulesList(config: $model.roll, tint: Theme.cyan, showsGoal: true)
                            }
                            .padding(20)
                        }
                        .frame(maxWidth: 420)
                        Rectangle().fill(Theme.haze).frame(width: 1).ignoresSafeArea(edges: .bottom)
                        CoachScrollView {
                            VStack(spacing: 28) {
                                RollHeadline(config: model.roll, distribution: distribution)
                                details($model.roll)
                            }
                            .padding(20)
                            .readableWidth(720)
                        }
                    }
                } else {
                    CoachScrollView {
                        VStack(spacing: 28) {
                            PoolBuilder(config: $model.roll)
                            RollHeadline(config: model.roll, distribution: distribution)
                            RulesList(config: $model.roll, tint: Theme.cyan, showsGoal: true)
                            details($model.roll)
                        }
                        .padding()
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                RollBar(entry: lastRoll, canRoll: !model.roll.isEmpty) { model.rollDice() }
            }
            .diceyScreen("Roll")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Presets", systemImage: "books.vertical") { showingPresets = true }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Group {
                        Button("Open in Design", systemImage: "pencil.and.ruler") { model.design(model.roll) }
                        Button("Save", systemImage: "bookmark") {
                            saveName = Notation.format(model.roll)
                            saving = true
                        }
                    }
                    .disabled(model.roll.isEmpty)
                }
            }
            .sheet(isPresented: $showingPresets) {
                PresetsSheet { model.roll = $0 }
            }
            .alert("Save roll", isPresented: $saving) {
                TextField("Name", text: $saveName)
                Button("Save") {
                    let name = saveName.trimmingCharacters(in: .whitespaces)
                    model.save(model.roll, named: name.isEmpty ? Notation.format(model.roll) : name)
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Saved rolls appear in Design, where you can compare them.")
            }
        }
        .task(id: model.roll) {
            // A short pause lets rapid taps settle before calculating.
            try? await Task.sleep(for: .milliseconds(60))
            guard !Task.isCancelled else { return }
            let result = await Engine.distribution(of: model.roll)
            if !Task.isCancelled { distribution = result }
        }
    }

    @ViewBuilder
    private func details(_ config: Binding<RollConfig>) -> some View {
        if let distribution {
            TargetFinder(config: config, distribution: distribution)
            OddsTable(distribution: distribution, goal: config.wrappedValue.goal, unit: config.wrappedValue.unit)
        }
    }

    /// The latest roll, shown only while it still matches the pool being built.
    private var lastRoll: HistoryEntry? {
        model.history.first.flatMap { $0.config == model.roll ? $0 : nil }
    }
}

// MARK: - Roll bar

struct RollBar: View {
    let entry: HistoryEntry?
    let canRoll: Bool
    let roll: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            if let entry {
                HStack(spacing: 12) {
                    RolledDiceRow(dice: entry.result.dice, counts: entry.config.countsSuccesses ? entry.config.success : nil)
                    VStack(alignment: .trailing, spacing: 0) {
                        Text("\(entry.result.total)")
                            .font(.figure)
                            .foregroundStyle(Theme.amber)
                            .contentTransition(.numericText(value: Double(entry.result.total)))
                        if let success = entry.isSuccess {
                            Text(success ? "Success" : "Miss")
                                .font(.system(.subheadline, weight: .bold))
                                .foregroundStyle(success ? Theme.mint : Theme.rose)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            Button(action: roll) {
                Text("Roll")
                    .font(.system(.title3, weight: .heavy))
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .foregroundStyle(Theme.night)
                    .background(canRoll ? Theme.amber : Theme.haze, in: Capsule())
            }
            .disabled(!canRoll)
            .coachMark(.rollButton)
            .sensoryFeedback(.impact(weight: .heavy), trigger: entry?.id)
        }
        .padding(.horizontal)
        .padding(.vertical, 10)
        .readableWidth(560)
        .background(Theme.night)
        .overlay(alignment: .top) { Rectangle().fill(Theme.haze).frame(height: 1) }
        .animation(.snappy, value: entry?.id)
    }
}

/// Each die as it landed. Dropped dice fade, explosions get a spark, rerolled
/// dice get an arrow, and in success pools the dice that succeeded light up.
struct RolledDiceRow: View {
    let dice: [RolledDie]
    /// In a counted pool, the dice that pass light up.
    var counts: FaceTest? = nil
    var size: CGFloat = 40

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 6) {
                ForEach(Array(dice.enumerated()), id: \.offset) { _, die in glyph(die) }
            }
            .padding(.vertical, 6)
        }
        .scrollIndicators(.hidden)
        .accessibilityElement()
        .accessibilityLabel("Dice: " + dice.filter { !$0.isDropped }.map { label($0) }.joined(separator: ", "))
    }

    private func glyph(_ die: RolledDie) -> some View {
        let lit = !die.isDropped && (counts?.test(die.value) ?? true)
        return DieGlyph(kind: die.kind, text: label(die),
                        color: die.isDropped ? Theme.mist : counts != nil ? Theme.mint : Theme.amber,
                        filled: lit, size: size)
            .overlay(alignment: .topTrailing) {
                if die.isExplosion || die.rolls.count > 1 {
                    Image(systemName: "sparkle")
                        .font(.system(size: size * 0.28, weight: .bold))
                        .foregroundStyle(Theme.orchid)
                        .offset(x: 3, y: -3)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if die.wasRerolled {
                    Image(systemName: "arrow.trianglehead.counterclockwise")
                        .font(.system(size: size * 0.24, weight: .bold))
                        .foregroundStyle(Theme.cyan)
                        .offset(x: 3, y: 3)
                }
            }
            .opacity(die.isDropped ? 0.6 : 1)
            .accessibilityHidden(true)
    }

    private func label(_ die: RolledDie) -> String {
        die.kind == .fudge ? ["−", "0", "+"][die.value + 1] : "\(die.value)"
    }
}

// MARK: - Presets

struct PresetsSheet: View {
    let choose: (RollConfig) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(Preset.sections, id: \.title) { section in
                    Section(section.title) {
                        ForEach(section.presets) { preset in
                            Button {
                                choose(preset.config)
                                dismiss()
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(preset.name).font(.headline).foregroundStyle(Theme.moon)
                                    Text(preset.detail).font(.subheadline).foregroundStyle(Theme.mist)
                                    Text(preset.notation)
                                        .font(.system(.subheadline, weight: .semibold))
                                        .foregroundStyle(Theme.cyan)
                                }
                                .padding(.vertical, 2)
                            }
                            .listRowBackground(Theme.dusk)
                        }
                    }
                }
            }
            .diceyScreen("Presets", showsHelp: false)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
        }
        .presentationBackground(Theme.night)
    }
}
