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
    @State private var card: Image?
    /// Set when the battle can't be worked out, e.g. an attack's text has a mistake.
    @State private var failed = false
    @State private var editingSecond = false
    @State private var saving = false
    @State private var saveName = ""

    var body: some View {
        VStack(spacing: 28) {
            results.coachMark(.battleResults)
            Group {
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
            .coachMark(.battleSides)
        }
        .task(id: battle) {
            try? await Task.sleep(for: .milliseconds(80))
            guard !Task.isCancelled else { return }
            let r = await BattleMath.analyse(battle)
            guard !Task.isCancelled else { return }
            failed = r == nil
            result = r
            card = r.map { BattleCard(battle: battle, result: $0).renderedImage } ?? nil
        }
        .alert("Save encounter", isPresented: $saving) {
            TextField("Name", text: $saveName)
            Button("Save") {
                let name = saveName.trimmingCharacters(in: .whitespaces)
                model.save(battle, named: name.isEmpty ? title : name)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Saved encounters can be reopened from this menu. Saving under an existing name updates it.")
        }
    }

    private var title: String { "\(battle.first.displayName) vs \(battle.second.displayName)" }

    // MARK: Results

    @ViewBuilder
    private var results: some View {
        if let result {
            let (a, b) = (battle.first.displayName, battle.second.displayName)
            VStack(alignment: .leading, spacing: 16) {
                BattleSummary(battle: battle, result: result)

                HStack(spacing: 12) {
                    OptionPicker(selection: $battle.initiative, options: Battle.Initiative.allCases, title: {
                        switch $0 {
                        case .first: "\(a) acts first"
                        case .second: "\(b) acts first"
                        case .random: "Either may act first"
                        }
                    })
                    Spacer()
                    encountersMenu
                    if let card {
                        ShareLink(item: card, subject: Text(title), message: Text(result.report(battle)),
                                  preview: SharePreview(title, image: card)) {
                            Label("Share", systemImage: "square.and.arrow.up")
                        }
                    }
                }
                .font(.system(.body, weight: .semibold))
                .foregroundStyle(Theme.cyan)

                DownChart(result: result)
            }
        } else if failed {
            Label("One side’s attack roll has a mistake. Open “Attack as text” below to fix it.",
                  systemImage: "exclamationmark.triangle")
                .foregroundStyle(Theme.rose)
                .frame(maxWidth: .infinity, minHeight: 120)
        } else {
            ProgressView().tint(Theme.mist).frame(maxWidth: .infinity, minHeight: 120)
        }
    }

    /// Save the current battle, or reopen or delete a saved one.
    private var encountersMenu: some View {
        Menu {
            Button("Save encounter…", systemImage: "square.and.arrow.down") {
                saveName = title
                saving = true
            }
            if !model.encounters.isEmpty {
                Section("Open") {
                    ForEach(model.encounters) { saved in
                        Button(saved.name) { battle = saved.battle }
                    }
                }
                Menu("Delete", systemImage: "trash") {
                    ForEach(model.encounters) { saved in
                        Button(saved.name, role: .destructive) { model.encounters.removeAll { $0.id == saved.id } }
                    }
                }
            }
        } label: {
            Label("Encounters", systemImage: "tray.full")
        }
    }
}

/// Who wins and how: the headline figures, the win bar and the sentences.
private struct BattleSummary: View {
    let battle: Battle
    let result: BattleResult

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                figure("\(battle.first.displayName) wins", result.firstWins, Theme.cyan, .leading)
                Spacer()
                figure("\(battle.second.displayName) wins", result.secondWins, Theme.amber, .trailing)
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

            VStack(alignment: .leading, spacing: 6) {
                ForEach(result.sentences(battle), id: \.self) { Text($0) }
            }
            .font(.subheadline)
            .foregroundStyle(Theme.mist)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func figure(_ label: String, _ chance: Double, _ color: Color, _ alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 0) {
            Text(chance.percent).font(.figure).foregroundStyle(color)
            Text(label).font(.system(.subheadline, weight: .semibold)).foregroundStyle(Theme.moon).lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Chance each side has dropped the other by each round, ignoring who wins.
private struct DownChart: View {
    let result: BattleResult

    var body: some View {
        let last = min(BattleMath.maxRounds, max(result.firstDrops.step(reaching: 0.99) ?? 30,
                                                 result.secondDrops.step(reaching: 0.99) ?? 30))
        VStack(alignment: .leading, spacing: 8) {
            Text("Down by round").font(.section).foregroundStyle(Theme.moon)
            Text("How likely each side is to have dropped the other by each round, if the fight went on that long.")
                .font(.footnote)
                .foregroundStyle(Theme.mist)
                .fixedSize(horizontal: false, vertical: true)
            Chart {
                line(result.firstDrops, last, "first", Theme.cyan)
                line(result.secondDrops, last, "second", Theme.amber)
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

    private func line(_ drops: [Double], _ last: Int, _ series: String, _ color: Color) -> some ChartContent {
        var total = 0.0
        let points = (0..<last).map { i -> (round: Int, chance: Double) in
            total += i < drops.count ? drops[i] : 0
            return (i + 1, total)
        }
        return ForEach(points, id: \.round) { point in
            LineMark(x: .value("Round", point.round), y: .value("Chance", point.chance), series: .value("Side", series))
                .foregroundStyle(color)
                .interpolationMethod(.monotone)
                .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
        }
    }
}

/// A picture of the battle for sharing or keeping: the result, the chart and
/// the setup that produced it, on the brand's night table.
private struct BattleCard: View {
    let battle: Battle
    let result: BattleResult

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("\(battle.first.displayName) vs \(battle.second.displayName)")
                .font(.system(.largeTitle, weight: .heavy))
                .foregroundStyle(Theme.moon)
            BattleSummary(battle: battle, result: result)
            DownChart(result: result)
            Text(result.report(battle).components(separatedBy: "\n\n").last ?? "")
                .font(.system(.footnote, design: .monospaced))
                .foregroundStyle(Theme.mist)
        }
        .fontDesign(.rounded)
        .padding(32)
        .frame(width: 640)
        .background(Theme.night)
        .environment(\.colorScheme, .dark)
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
