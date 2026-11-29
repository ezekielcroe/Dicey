//
//  DistributionChart.swift
//  Dicey
//
//  The signature chart: bars under a curve, both in the icon's gradient.
//  Bars that miss the goal fade back so the winning region reads at a glance.
//

import SwiftUI
import Charts

struct DistributionChart: View {
    let distribution: Distribution
    var goal: (comparison: Comparison, target: Int)? = nil
    @Binding var selection: Int?

    var body: some View {
        let outcomes = distribution.outcomes
        // Bars sit on a numeric axis, so their width is given in result units.
        let halfWidth = outcomes.count > 40 ? 0.45 : 0.25
        Chart {
            ForEach(outcomes, id: \.value) { outcome in
                RectangleMark(xStart: .value("Result", Double(outcome.value) - halfWidth),
                              xEnd: .value("Result", Double(outcome.value) + halfWidth),
                              yStart: .value("Chance", 0), yEnd: .value("Chance", outcome.p))
                    .foregroundStyle(meetsGoal(outcome.value) ? Theme.curve(at: position(outcome.value)) : Theme.haze)
                    .cornerRadius(2)
            }
            // The curve only helps when there are enough bars to suggest a shape.
            if outcomes.count >= 5 {
                ForEach(outcomes, id: \.value) { outcome in
                    LineMark(x: .value("Result", outcome.value), y: .value("Chance", outcome.p))
                        .interpolationMethod(.monotone)
                        .foregroundStyle(Theme.curve)
                        .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                }
            }
            if let goal {
                RuleMark(x: .value("Goal", Double(goal.target) + boundaryOffset(goal.comparison)))
                    .foregroundStyle(Theme.moon.opacity(0.8))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
            }
            if let selection {
                RuleMark(x: .value("Selected", selection))
                    .foregroundStyle(Theme.amber)
                    .lineStyle(StrokeStyle(lineWidth: 1.5))
            }
        }
        .chartXSelection(value: $selection)
        .chartXScale(domain: Double(outcomes.first!.value) - 0.5 ... Double(outcomes.last!.value) + 0.5)
        .diceyAxes()
        .accessibilityLabel("Distribution of results")
        .accessibilityValue("From \(distribution.lowest) to \(distribution.highest), averaging \(distribution.mean.formatted(.number.precision(.fractionLength(1))))")
    }

    private func position(_ value: Int) -> Double {
        let range = distribution.visibleRange
        return range.count > 1 ? Double(value - range.lowerBound) / Double(range.count - 1) : 0.5
    }

    private func meetsGoal(_ value: Int) -> Bool {
        goal.map { $0.comparison.test(value, against: $0.target) } ?? true
    }

    /// Draws the goal line between the last missing and first meeting bar;
    /// "exactly" and "not" goals sit on the bar itself.
    private func boundaryOffset(_ comparison: Comparison) -> Double {
        switch comparison {
        case .atLeast, .less: -0.5
        case .atMost, .greater: 0.5
        case .equal, .notEqual: 0
        }
    }
}

extension View {
    /// Quiet axes for every Dicey chart: percentages up the side, results along the bottom.
    func diceyAxes() -> some View {
        self
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
                    AxisGridLine().foregroundStyle(Theme.haze.opacity(0.5))
                    AxisValueLabel {
                        Text((value.as(Double.self) ?? 0).formatted(.percent.precision(.fractionLength(0))))
                    }
                    .foregroundStyle(Theme.mist)
                }
            }
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 8)) { AxisValueLabel().foregroundStyle(Theme.mist) }
            }
    }
}
