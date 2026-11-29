//
//  MechanicAnalysis.swift
//  Dicey
//
//  What a mechanic does: how often each outcome happens, how the result is
//  spread, and a test roll. Param sliders try other values without changing
//  the mechanic's saved defaults.
//

import SwiftUI
import Charts

struct MechanicAnalysis: View {
    let name: String
    let mechanic: Mechanic
    /// Param values being tried, by name. Missing names use the mechanic's value.
    @Binding var overrides: [String: Int]

    @State private var result: MechanicResult?
    @State private var roll: MechanicRoll?
    @State private var card: Image?

    private struct Inputs: Hashable { let mechanic: Mechanic; let params: [String: Int] }

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            if !mechanic.issues.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Fix these to see the odds").font(.section).foregroundStyle(Theme.rose)
                    ForEach(mechanic.issues, id: \.self) { Label($0, systemImage: "exclamationmark.circle") }
                        .foregroundStyle(Theme.moon)
                }
            } else {
                if !mechanic.params.isEmpty { sliders }
                if let result {
                    headline(result)
                    OutcomeChart(result: result, outcomes: mechanic.outcomes.map(\.name))
                        .frame(height: 220)
                        .padding(16)
                        .background(Theme.dusk, in: RoundedRectangle(cornerRadius: 24))
                } else {
                    ProgressView().tint(Theme.mist).frame(maxWidth: .infinity, minHeight: 200)
                }
                testRoll
            }
        }
        .task(id: Inputs(mechanic: mechanic, params: overrides)) {
            try? await Task.sleep(for: .milliseconds(60))
            guard !Task.isCancelled, mechanic.issues.isEmpty else { return }
            let r = await Engine.evaluate(mechanic, params: overrides)
            guard !Task.isCancelled, let r else { return }
            result = r
            card = ShareCard(name: name, mechanic: mechanic, result: r).image
        }
    }

    // MARK: Params

    private var sliders: some View {
        VStack(alignment: .leading, spacing: 4) {
            SectionTitle(text: "Try values")
            ForEach(mechanic.params, id: \.name) { param in
                let value = overrides[param.name] ?? param.value
                HStack(spacing: 12) {
                    Text(param.name)
                        .font(.system(.body, design: .monospaced, weight: .semibold))
                        .foregroundStyle(Theme.violet)
                        .frame(minWidth: 70, alignment: .leading)
                    Slider(value: Binding { Double(value) } set: { overrides[param.name] = Int($0.rounded()) },
                           in: Double(param.range.lowerBound)...Double(max(param.range.upperBound, param.range.lowerBound + 1)),
                           step: 1)
                        .tint(Theme.violet)
                        .accessibilityLabel(param.name)
                        .accessibilityValue("\(value)")
                    Text("\(value)")
                        .font(.system(.body, weight: .bold).monospacedDigit())
                        .foregroundStyle(Theme.moon)
                        .frame(minWidth: 36, alignment: .trailing)
                    Button("Reset", systemImage: "arrow.uturn.backward") { overrides[param.name] = nil }
                        .labelStyle(.iconOnly)
                        .foregroundStyle(Theme.mist)
                        .opacity(value == param.value ? 0 : 1)
                        .disabled(value == param.value)
                }
            }
        }
    }

    // MARK: Headline

    @ViewBuilder
    private func headline(_ r: MechanicResult) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if let card {
                ShareLink(item: card, preview: SharePreview(name, image: card)) {
                    Label("Share as image", systemImage: "square.and.arrow.up")
                }
                .font(.footnote.bold())
                .foregroundStyle(Theme.cyan)
            }
            if mechanic.outcomes.isEmpty {
                let figure = Text(r.result.mean.formatted(.number.precision(.fractionLength(0...1))))
                    .font(.figure).foregroundStyle(Theme.cyan)
                Text("Averages \(figure)")
                    .font(.system(.title2, weight: .semibold))
                    .foregroundStyle(Theme.moon)
            } else {
                OutcomeStrip(names: mechanic.outcomes.map(\.name), chances: r.outcomeChances)
            }
            Text(summary(r))
                .font(.subheadline)
                .foregroundStyle(Theme.mist)
        }
    }

    private func summary(_ r: MechanicResult) -> String {
        let d = r.result
        let spread = "The result averages \(d.mean.formatted(.number.precision(.fractionLength(1)))), and 8 in 10 land from \(d.percentile(0.1)) to \(d.percentile(0.9))."
        return r.isExact ? spread : spread + " Estimated from \(Engine.simulationRolls.formatted()) simulated rolls; this mechanic is too large to calculate exactly."
    }

    // MARK: Test roll

    private var testRoll: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                SectionTitle(text: "Test roll")
                Button("Roll once") {
                    var rng = SystemRandomNumberGenerator()
                    if let program = Program(mechanic, params: overrides) {
                        withAnimation(.snappy) { roll = Roller.roll(program, using: &rng) }
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.amber)
                .foregroundStyle(Theme.night)
                .sensoryFeedback(.impact(weight: .medium), trigger: roll?.result)
            }
            if let roll, roll.pools.count == mechanic.pools.count {
                ForEach(mechanic.pools.indices, id: \.self) { i in
                    HStack(spacing: 10) {
                        Text(mechanic.pools[i].name)
                            .font(.system(.footnote, design: .monospaced, weight: .semibold))
                            .foregroundStyle(Theme.cyan)
                            .frame(minWidth: 56, alignment: .leading)
                        RolledDiceRow(dice: roll.pools[i], counts: mechanic.pools[i].counts, size: 34)
                    }
                }
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text("\(roll.result)").font(.figure).foregroundStyle(Theme.amber)
                    if let o = roll.outcome, o < mechanic.outcomes.count {
                        Text(mechanic.outcomes[o].name)
                            .font(.system(.title3, weight: .bold))
                            .foregroundStyle(Theme.outcome(o))
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

// MARK: - Outcome views

/// How often each outcome happens, as one stacked bar and a legend.
struct OutcomeStrip: View {
    let names: [String]
    let chances: [Double]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            GeometryReader { geo in
                HStack(spacing: 2) {
                    ForEach(chances.indices, id: \.self) { i in
                        Theme.outcome(i).frame(width: max(0, geo.size.width * chances[i] - 2))
                    }
                }
                .clipShape(Capsule())
            }
            .frame(height: 14)
            .accessibilityHidden(true)

            ForEach(names.indices, id: \.self) { i in
                HStack(spacing: 10) {
                    Circle().fill(Theme.outcome(i)).frame(width: 10, height: 10)
                    Text(names[i]).foregroundStyle(Theme.moon)
                    Spacer(minLength: 8)
                    Text((i < chances.count ? chances[i] : 0).percent)
                        .font(.system(.title3, weight: .heavy).monospacedDigit())
                        .foregroundStyle(Theme.outcome(i))
                        .fixedSize()
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// The result's distribution, each bar split by the outcome it lands in.
/// Without outcomes, it's the signature gradient chart.
struct OutcomeChart: View {
    let result: MechanicResult
    let outcomes: [String]
    @State private var selection: Int?

    var body: some View {
        if outcomes.isEmpty {
            DistributionChart(distribution: result.result, selection: $selection)
        } else {
            let range = result.result.visibleRange
            Chart {
                ForEach(Array(range), id: \.self) { value in
                    ForEach(segments(value), id: \.index) { s in
                        RectangleMark(xStart: .value("Result", Double(value) - 0.4),
                                      xEnd: .value("Result", Double(value) + 0.4),
                                      yStart: .value("Chance", s.start), yEnd: .value("Chance", s.end))
                            .foregroundStyle(s.index < 0 ? Theme.haze : Theme.outcome(s.index))
                    }
                }
            }
            .chartXScale(domain: Double(range.lowerBound) - 0.5 ... Double(range.upperBound) + 0.5)
            .diceyAxes()
            .accessibilityLabel("Results, coloured by outcome")
        }
    }

    /// Stacks each outcome's share of one result; whatever no outcome claims sits on top.
    private func segments(_ value: Int) -> [(index: Int, start: Double, end: Double)] {
        var out: [(Int, Double, Double)] = []
        var y = 0.0
        for (i, byResult) in result.resultByOutcome.enumerated() {
            if let p = byResult[value], p > 0 { out.append((i, y, y + p)); y += p }
        }
        let rest = result.result.p(value) - y
        if rest > 1e-9 { out.append((-1, y, y + rest)) }
        return out
    }
}

// MARK: - Share card

/// A self-contained picture of a mechanic for sharing: its name, its text,
/// how often each outcome happens, and the chart, on the brand's night table.
struct ShareCard: View {
    let name: String
    let mechanic: Mechanic
    let result: MechanicResult

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text(name).font(.system(.largeTitle, weight: .heavy)).foregroundStyle(Theme.moon)
            Text(Notation.format(mechanic))
                .font(.system(.footnote, design: .monospaced))
                .foregroundStyle(Theme.mist)
            if !mechanic.outcomes.isEmpty {
                OutcomeStrip(names: mechanic.outcomes.map(\.name), chances: result.outcomeChances)
            }
            OutcomeChart(result: result, outcomes: mechanic.outcomes.map(\.name))
                .frame(height: 220)
            Text(result.isExact ? "Exact odds, calculated with Dicey" : "Estimated odds, simulated with Dicey")
                .font(.caption)
                .foregroundStyle(Theme.mist)
        }
        .fontDesign(.rounded)
        .padding(32)
        .frame(width: 640)
        .background(Theme.night)
        .environment(\.colorScheme, .dark)
    }

    @MainActor var image: Image? {
        let renderer = ImageRenderer(content: self)
        renderer.scale = 2
        return renderer.uiImage.map { Image(uiImage: $0) }
    }
}
