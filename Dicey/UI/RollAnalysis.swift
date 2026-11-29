//
//  RollAnalysis.swift
//  Dicey
//
//  What a roll does: the answer in words, the chart, a target finder and the
//  odds for every possible target.
//

import SwiftUI
import TipKit

/// The answer in words over the chart. Drag across the chart to inspect a result.
struct RollHeadline: View {
    @Environment(AppModel.self) private var model
    let config: RollConfig
    let distribution: Distribution?

    @State private var selection: Int?

    var body: some View {
        if let distribution {
            VStack(alignment: .leading, spacing: 16) {
                answer(distribution)
                chart(distribution)
            }
        } else if config.isEmpty {
            Text("Add dice to see the odds.")
                .font(.title3)
                .foregroundStyle(Theme.mist)
                .frame(maxWidth: .infinity, minHeight: 120)
        } else {
            ProgressView().tint(Theme.mist).frame(maxWidth: .infinity, minHeight: 120)
        }
    }

    // MARK: Answer

    /// The headline, written as a sentence with the figure set large inside it.
    private func answer(_ d: Distribution) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Group {
                if let goal = config.goal {
                    let figure = Text(d.chance(goal.comparison, goal.target).percent)
                        .font(.figure).foregroundStyle(Theme.mint)
                    Text("\(figure) chance of \(goal.comparison.phrase(goal.target))\(config.unit)")
                } else {
                    let figure = Text(d.mean.formatted(.number.precision(.fractionLength(0...1))))
                        .font(.figure).foregroundStyle(Theme.cyan)
                    Text("Averages \(figure)\(config.unit)")
                }
            }
            .font(.system(.title2, weight: .semibold))
            .foregroundStyle(Theme.moon)

            Text(summary(d))
                .font(.subheadline)
                .foregroundStyle(Theme.mist)
        }
        .accessibilityElement(children: .combine)
    }

    private func summary(_ d: Distribution) -> String {
        let low = d.percentile(0.1), high = d.percentile(0.9)
        let spread = low == high ? "Nearly every roll is \(low)" : "8 in 10 rolls land from \(low) to \(high)"
        return d.isExact ? "\(spread)." : "\(spread). Estimated from \(Engine.simulationRolls.formatted()) simulated rolls; this pool is too large to calculate exactly."
    }

    // MARK: Chart

    private func chart(_ d: Distribution) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            DistributionChart(distribution: d, goal: config.goal, selection: $selection)
                .frame(height: 220)
                .diceyTip(ChartTip())

            if let selection {
                HStack(spacing: 16) {
                    stat("Exactly \(selection)", d.p(selection).percent)
                    stat("\(selection) or more", d.chance(.atLeast, selection).percent)
                    stat("\(selection) or less", d.chance(.atMost, selection).percent)
                }
            } else {
                HStack(spacing: 16) {
                    stat("Range", "\(d.lowest)–\(d.highest)")
                    stat("Median", "\(d.percentile(0.5))")
                    stat("Spread", "±" + d.standardDeviation.formatted(.number.precision(.fractionLength(1))))
                }
            }
        }
        .padding(16)
        .background(Theme.dusk, in: RoundedRectangle(cornerRadius: 24))
        .coachMark(.chart)
    }

    private func stat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption).foregroundStyle(Theme.mist)
            Text(value).font(.system(.headline).monospacedDigit()).foregroundStyle(Theme.moon)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Unit appended to results, so success pools read "3 successes".
extension RollConfig {
    var unit: String { countsSuccesses ? " successes" : "" }
}

// MARK: - Target finder

/// "What should the target be for a 65% chance?"
struct TargetFinder: View {
    @Binding var config: RollConfig
    let distribution: Distribution
    @State private var desired = 0.65

    var body: some View {
        let comparison = config.hasGoal ? config.goalComparison : .atLeast
        let found = distribution.target(for: desired, comparison)

        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(text: "Find a target")
            HStack {
                Text("For a \(desired.formatted(.percent.precision(.fractionLength(0)))) chance")
                    .font(.system(.body, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(Theme.moon)
                Slider(value: $desired, in: 0.05...0.95, step: 0.05)
                    .tint(Theme.cyan)
                    .accessibilityLabel("Desired chance")
            }
            HStack {
                Text("Set the goal to \(comparison.phrase(found.target)): \(found.chance.percent).")
                    .foregroundStyle(Theme.mist)
                Spacer()
                Button("Use") {
                    config.hasGoal = true
                    config.goalComparison = comparison
                    config.goalTarget = found.target
                }
                .buttonStyle(.bordered)
                .tint(Theme.cyan)
                .disabled(config.hasGoal && config.goalTarget == found.target)
            }
        }
        .coachMark(.targetFinder)
    }
}

// MARK: - Odds table

struct OddsTable: View {
    let distribution: Distribution
    let goal: (comparison: Comparison, target: Int)?
    let unit: String
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.snappy) { expanded.toggle() }
            } label: {
                HStack {
                    Text("Odds for every result").font(.section)
                    Spacer()
                    Image(systemName: "chevron.down").rotationEffect(.degrees(expanded ? 180 : 0))
                }
                .foregroundStyle(Theme.moon)
                .padding(.vertical, 8)
                .contentShape(Rectangle())
            }
            .accessibilityAddTraits(.isHeader)

            if expanded {
                Grid(alignment: .trailing, horizontalSpacing: 12, verticalSpacing: 0) {
                    GridRow {
                        Text("Result\(unit)").gridColumnAlignment(.leading)
                        Text("Exactly")
                        Text("Or more")
                        Text("Or less")
                    }
                    .font(.caption)
                    .foregroundStyle(Theme.mist)
                    .padding(.vertical, 6)

                    ForEach(Array(distribution.visibleRange), id: \.self) { value in
                        GridRow {
                            Text("\(value)").gridColumnAlignment(.leading).fontWeight(.bold)
                            Text(distribution.p(value).percent)
                            Text(distribution.chance(.atLeast, value).percent)
                            Text(distribution.chance(.atMost, value).percent)
                        }
                        .font(.system(.subheadline).monospacedDigit())
                        .foregroundStyle(goal?.target == value ? Theme.amber : Theme.moon)
                        .padding(.vertical, 6)
                        Divider().overlay(Theme.haze.opacity(0.5))
                    }
                }
            }
        }
    }
}
