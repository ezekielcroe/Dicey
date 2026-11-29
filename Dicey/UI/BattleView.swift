//
//  BattleView.swift
//  Dicey
//
//  Versus in battle mode: two sides trade attacks until one drops. Built for
//  balancing encounters: how often the party wins, how long it takes, and how
//  much each side hits for.
//

import SwiftUI
import Charts

struct BattleView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Binding var battle: Battle

    @State private var result: BattleResult?
    @State private var editingSecond = false

    var body: some View {
        VStack(spacing: 28) {
            results
            if sizeClass == .regular {
                HStack(alignment: .top, spacing: 24) {
                    CombatantEditor(combatant: $battle.first, opponent: battle.second.displayName, tint: Theme.cyan)
                    CombatantEditor(combatant: $battle.second, opponent: battle.first.displayName, tint: Theme.amber)
                }
            } else {
                Picker("Edit", selection: $editingSecond) {
                    Text(battle.first.displayName).tag(false)
                    Text(battle.second.displayName).tag(true)
                }
                .pickerStyle(.segmented)
                if editingSecond {
                    CombatantEditor(combatant: $battle.second, opponent: battle.first.displayName, tint: Theme.amber)
                } else {
                    CombatantEditor(combatant: $battle.first, opponent: battle.second.displayName, tint: Theme.cyan)
                }
            }
        }
        .task(id: battle) {
            try? await Task.sleep(for: .milliseconds(80))
            guard !Task.isCancelled else { return }
            let r = await BattleMath.analyse(battle)
            if !Task.isCancelled { result = r }
        }
    }

    // MARK: Results

    @ViewBuilder
    private var results: some View {
        if let result {
            let (a, b) = (battle.first.displayName, battle.second.displayName)
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .firstTextBaseline) {
                    figure("\(a) wins", result.firstWins, Theme.cyan, .leading)
                    Spacer()
                    figure("\(b) wins", result.secondWins, Theme.amber, .trailing)
                }
                GeometryReader { geo in
                    HStack(spacing: 2) {
                        Theme.cyan.frame(width: geo.size.width * result.firstWins)
                        Theme.haze.frame(width: geo.size.width * result.undecided)
                        Theme.amber
                    }
                    .clipShape(Capsule())
                }
                .frame(height: 12)
                .accessibilityHidden(true)

                OptionPicker(selection: $battle.initiative, options: Battle.Initiative.allCases, title: {
                    switch $0 {
                    case .first: "\(a) acts first"
                    case .second: "\(b) acts first"
                    case .random: "Either may act first"
                    }
                })

                VStack(alignment: .leading, spacing: 6) {
                    Text(sentence(a, b, result.firstDamage, result.firstDrops))
                    Text(sentence(b, a, result.secondDamage, result.secondDrops))
                    if result.undecided > 0.0005 {
                        Text("\(result.undecided.percent) of fights are still going after \(BattleMath.maxRounds) rounds.")
                    }
                }
                .font(.subheadline)
                .foregroundStyle(Theme.mist)

                downChart(result)
            }
        } else {
            ProgressView().tint(Theme.mist).frame(maxWidth: .infinity, minHeight: 120)
        }
    }

    private func figure(_ label: String, _ chance: Double, _ color: Color, _ alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 0) {
            Text(chance.percent).font(.figure).foregroundStyle(color)
            Text(label).font(.system(.subheadline, weight: .semibold)).foregroundStyle(Theme.moon).lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }

    /// "Hero deals 6.4 a round and drops Ogre in about 7 rounds (9 in 10 fights by round 11)."
    private func sentence(_ name: String, _ target: String, _ damage: Distribution, _ drops: [Double]) -> String {
        let perRound = damage.mean.formatted(.number.precision(.fractionLength(1)))
        guard let median = round(drops, reaching: 0.5) else {
            return "\(name) deals \(perRound) a round and rarely drops \(target) within \(BattleMath.maxRounds) rounds."
        }
        let late = round(drops, reaching: 0.9).map { ", 9 in 10 fights by round \($0)" } ?? ""
        return "\(name) deals \(perRound) a round and usually drops \(target) by round \(median)\(late)."
    }

    /// The first round by which the target is down with at least this chance.
    private func round(_ drops: [Double], reaching q: Double) -> Int? {
        var total = 0.0
        for (i, p) in drops.enumerated() {
            total += p
            if total >= q - 1e-12 { return i + 1 }
        }
        return nil
    }

    /// Chance each side has dropped the other by each round, ignoring who wins.
    private func downChart(_ r: BattleResult) -> some View {
        let last = min(BattleMath.maxRounds, max(round(r.firstDrops, reaching: 0.99) ?? 30, round(r.secondDrops, reaching: 0.99) ?? 30))
        func cumulative(_ drops: [Double]) -> [(round: Int, chance: Double)] {
            var total = 0.0
            return (0..<last).map { i in
                total += i < drops.count ? drops[i] : 0
                return (i + 1, total)
            }
        }
        return VStack(alignment: .leading, spacing: 8) {
            Text("Down by round").font(.section).foregroundStyle(Theme.moon)
            Text("How likely each side is to have dropped the other by each round, if the fight went on that long.")
                .font(.footnote)
                .foregroundStyle(Theme.mist)
            Chart {
                ForEach(cumulative(r.firstDrops), id: \.round) { point in
                    LineMark(x: .value("Round", point.round), y: .value("Chance", point.chance),
                             series: .value("Side", "first"))
                        .foregroundStyle(Theme.cyan)
                        .interpolationMethod(.monotone)
                        .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                }
                ForEach(cumulative(r.secondDrops), id: \.round) { point in
                    LineMark(x: .value("Round", point.round), y: .value("Chance", point.chance),
                             series: .value("Side", "second"))
                        .foregroundStyle(Theme.amber)
                        .interpolationMethod(.monotone)
                        .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                }
            }
            .chartYScale(domain: 0...1)
            .diceyAxes()
            .chartXAxisLabel("Round")
            .frame(height: 180)
            .accessibilityLabel("Chance each side is down by each round")
        }
        .padding(16)
        .background(Theme.dusk, in: RoundedRectangle(cornerRadius: 24))
    }
}

// MARK: - One side

private struct CombatantEditor: View {
    @Environment(AppModel.self) private var model
    @Binding var combatant: Combatant
    let opponent: String
    let tint: Color
    @State private var showsAttackText = false

    private var attack: Result<Mechanic, Notation.ParseError> {
        Result { () throws(Notation.ParseError) -> Mechanic in try Notation.parseMechanic(combatant.attack) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            TextField("Name", text: $combatant.name)
                .font(.system(.title2, weight: .heavy))
                .foregroundStyle(tint)
                .submitLabel(.done)
                .padding(.bottom, 8)
                .accessibilityLabel("Side name")

            SettingRow(title: "Hit points") {
                NumberStepper(value: $combatant.hp, range: 1...9999, tint: tint)
            }
            SettingRow(title: "Attacks a round", detail: "All aimed at \(opponent)") {
                NumberStepper(value: $combatant.attacks, range: 0...20, tint: tint)
            }
            SettingRow(title: "Attack roll", detail: "Its params, like the target’s armour, are set below") {
                Menu {
                    Button("d20 attack (built in)") { load(Combatant.d20Attack) }
                    ForEach(model.systems) { system in
                        if !system.mechanics.isEmpty {
                            Section(system.name) {
                                ForEach(system.mechanics) { saved in Button(saved.name) { load(saved.text) } }
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text("Choose").lineLimit(1)
                        Image(systemName: "chevron.up.chevron.down").font(.caption2)
                    }
                    .font(.system(.body, weight: .semibold))
                    .foregroundStyle(tint)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 36)
                    .background(Theme.dusk, in: Capsule())
                    .fixedSize()
                }
            }

            switch attack {
            case .success(let m):
                ForEach(m.params, id: \.name) { param in
                    SettingRow(title: param.name) {
                        NumberStepper(value: Binding { combatant.params[param.name] ?? param.value }
                                      set: { combatant.params[param.name] = $0 },
                                      range: min(param.range.lowerBound, -99)...max(param.range.upperBound, 999), tint: tint)
                    }
                }
                SectionTitle(text: "Damage")
                ForEach(m.outcomes, id: \.name) { outcome in
                    damageRow(outcome.name)
                }
            case .failure(let error):
                Label(error.line.map { "Line \($0): \(error.message)" } ?? error.message, systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(Theme.rose)
                    .padding(.vertical, 8)
            }

            DisclosureGroup("Attack as text", isExpanded: $showsAttackText) {
                TextEditor(text: $combatant.attack)
                    .font(.system(.footnote, design: .monospaced))
                    .fontDesign(.monospaced)
                    .foregroundStyle(Theme.moon)
                    .scrollContentBackground(.hidden)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .frame(minHeight: 180)
                    .padding(8)
                    .background(Theme.dusk, in: RoundedRectangle(cornerRadius: 12))
                    .accessibilityLabel("Attack text")
            }
            .tint(tint)
            .padding(.top, 12)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private func damageRow(_ outcome: String) -> some View {
        let text = combatant.damage[outcome] ?? ""
        let valid = text.trimmingCharacters(in: .whitespaces).isEmpty || BattleMath.damageRoll(text) != nil
        return SettingRow(title: outcome) {
            TextField("No damage", text: Binding { text } set: { combatant.damage[outcome] = $0 })
                .font(.system(.body, design: .monospaced))
                .multilineTextAlignment(.trailing)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.asciiCapable)
                .foregroundStyle(valid ? Theme.moon : Theme.rose)
                .frame(maxWidth: 160)
                .accessibilityLabel("Damage on \(outcome)")
        }
    }

    /// Swaps in another attack, keeping param values and damage for names it shares.
    private func load(_ text: String) {
        combatant.attack = text
        guard let m = try? Notation.parseMechanic(text) else { return }
        combatant.params = combatant.params.filter { key, _ in m.params.contains { $0.name == key } }
        combatant.damage = combatant.damage.filter { key, _ in m.outcomes.contains { $0.name == key } }
    }
}
