//
//  VersusScreen.swift
//  Dicey
//
//  Two rolls head to head: who wins, how often, and by how much. In battle
//  mode (BattleView), two sides trade attacks until one drops.
//  The sides wear the icon's two dice colours: cyan and amber.
//

import SwiftUI
import TipKit
import Charts

struct VersusScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.horizontalSizeClass) private var sizeClass

    @State private var contest: Contest?
    @State private var editingSecond = false

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            CoachScrollView {
                VStack(spacing: 28) {
                    Picker("Mode", selection: $model.versus.mode) {
                        ForEach(Versus.Mode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .diceyTip(BattleTip())

                    if model.versus.mode == .battle {
                        BattleView(battle: $model.versus.battle)
                    } else {
                        results.coachMark(.versusResults)
                        Group {
                            if sizeClass == .regular {
                                HStack(alignment: .top, spacing: 24) {
                                    editor($model.versus.first, tint: Theme.cyan)
                                    editor($model.versus.second, tint: Theme.amber)
                                }
                            } else {
                                sidePicker
                                if editingSecond {
                                    editor($model.versus.second, tint: Theme.amber)
                                } else {
                                    editor($model.versus.first, tint: Theme.cyan)
                                }
                            }
                        }
                        .coachMark(.versusEditors)
                    }
                }
                .padding()
                .readableWidth(sizeClass == .regular ? 1000 : 640)
            }
            .scrollDismissesKeyboard(.interactively)
            .diceyScreen("Versus")
            // The only editor lesson is about the second side; show it on narrow screens.
            .onChange(of: model.currentMark) { if model.currentMark == .versusEditors { editingSecond = true } }
        }
        .task(id: [model.versus.first.config, model.versus.second.config]) {
            try? await Task.sleep(for: .milliseconds(60))
            let (a, b) = (model.versus.first.config, model.versus.second.config)
            async let firstDist = Engine.distribution(of: a)
            async let secondDist = Engine.distribution(of: b)
            guard let first = await firstDist, let second = await secondDist else {
                if !Task.isCancelled { contest = nil }
                return
            }
            if !Task.isCancelled { contest = Contest(first, second) }
        }
    }

    // MARK: Results

    @ViewBuilder
    private var results: some View {
        let versus = model.versus
        if versus.first.config.isEmpty || versus.second.config.isEmpty {
            Text("Give both sides at least one die.")
                .font(.title3)
                .foregroundStyle(Theme.mist)
                .frame(maxWidth: .infinity, minHeight: 120)
        } else if let contest {
            let first = contest.firstWins(versus.tieRule)
            let second = contest.secondWins(versus.tieRule)
            let tie = versus.tieRule == .draw ? contest.tie : 0

            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .firstTextBaseline) {
                    outcome("\(versus.first.displayName) wins", first, Theme.cyan, alignment: .leading)
                    Spacer()
                    if tie > 0 { outcome("Tie", tie, Theme.mist, alignment: .center) }
                    Spacer()
                    outcome("\(versus.second.displayName) wins", second, Theme.amber, alignment: .trailing)
                }

                GeometryReader { geo in
                    HStack(spacing: 2) {
                        Theme.cyan.frame(width: geo.size.width * first)
                        Theme.haze.frame(width: geo.size.width * tie)
                        Theme.amber
                    }
                    .clipShape(Capsule())
                }
                .frame(height: 12)
                .accessibilityHidden(true)

                OptionPicker(selection: Bindable(model).versus.tieRule, options: TieRule.allCases,
                             title: \.rawValue)
                    .coachMark(.tieRule)

                marginChart(contest)
            }
        } else {
            ProgressView().tint(Theme.mist).frame(maxWidth: .infinity, minHeight: 120)
        }
    }

    private func outcome(_ label: String, _ chance: Double, _ color: Color,
                         alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 0) {
            Text(chance.percent).font(.figure).foregroundStyle(color)
            Text(label)
                .font(.system(.subheadline, weight: .semibold))
                .foregroundStyle(Theme.moon)
                .lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }

    private func marginChart(_ contest: Contest) -> some View {
        let names = (model.versus.first.displayName, model.versus.second.displayName)
        return VStack(alignment: .leading, spacing: 8) {
            Text("Margin of victory").font(.section).foregroundStyle(Theme.moon)
            Text("Bars to the right of zero are wins for \(names.0); to the left, wins for \(names.1).")
                .font(.footnote)
                .foregroundStyle(Theme.mist)

            Chart(contest.margin.outcomes, id: \.value) { outcome in
                BarMark(x: .value("Margin", outcome.value), y: .value("Chance", outcome.p))
                    .foregroundStyle(outcome.value > 0 ? Theme.cyan : outcome.value < 0 ? Theme.amber : Theme.haze)
                    .cornerRadius(2)
            }
            .diceyAxes()
            .frame(height: 180)
            .accessibilityLabel("Margin of victory chart")
        }
        .padding(16)
        .background(Theme.dusk, in: RoundedRectangle(cornerRadius: 24))
    }

    // MARK: Editors

    private var sidePicker: some View {
        HStack(spacing: 8) {
            sideButton(model.versus.first.displayName, tint: Theme.cyan, selected: !editingSecond) { editingSecond = false }
            sideButton(model.versus.second.displayName, tint: Theme.amber, selected: editingSecond) { editingSecond = true }
        }
    }

    private func sideButton(_ name: String, tint: Color, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text("Edit \(name)")
                .font(.system(.body, weight: .bold))
                .lineLimit(1)
                .frame(maxWidth: .infinity, minHeight: 44)
                .foregroundStyle(selected ? Theme.night : tint)
                .background(selected ? tint : Theme.dusk, in: Capsule())
        }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func editor(_ side: Binding<Versus.Side>, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            TextField("Name", text: side.name)
                .font(.system(.title2, weight: .heavy))
                .foregroundStyle(tint)
                .submitLabel(.done)
                .accessibilityLabel("Side name")
            PoolEditor(config: side.config, tint: tint, showsGoal: false)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}
