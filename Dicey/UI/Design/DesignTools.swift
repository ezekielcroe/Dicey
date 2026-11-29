//
//  DesignTools.swift
//  Dicey
//
//  Tools for tuning a mechanic, all measuring the same thing (the "focus"):
//  the chance of some outcomes together, or the average result.
//
//      Odds grid   the focus across two params, as a heat map
//      Solve       which param value gets the focus closest to a chance
//      Targets     checks the mechanic should pass, e.g. "Success 60–70%"
//      Compare     this mechanic beside others in its system
//      Over time   how often it comes up across rolls, and progress races
//

import SwiftUI
import Charts

struct DesignTools: View {
    @Environment(AppModel.self) private var model
    let id: SavedMechanic.ID
    let mechanic: Mechanic
    let overrides: [String: Int]
    /// Sets a param's saved value (used by Solve).
    let setParam: (String, Int) -> Void

    @State private var tool = Tool.grid
    @State private var focus: Metric?

    enum Tool: String, CaseIterable {
        case grid = "Grid", solve = "Solve", targets = "Targets", compare = "Compare", overTime = "Over time"
    }

    private var metric: Metric { focus ?? .defaultFocus(mechanic) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            SectionTitle(text: "Design tools")
            focusPicker
            FeelRow(mechanic: mechanic, overrides: overrides, metric: metric)
            Picker("Tool", selection: $tool) {
                ForEach(Tool.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)

            switch tool {
            case .grid: OddsGrid(mechanic: mechanic, overrides: overrides, metric: metric, targets: targets.wrappedValue)
            case .solve: SolveFor(mechanic: mechanic, overrides: overrides, metric: metric, setParam: setParam)
            case .targets: TargetsList(mechanic: mechanic, overrides: overrides, metric: metric, targets: targets)
            case .compare: VariantCompare(id: id, mechanic: mechanic, overrides: overrides, metric: metric)
            case .overTime: OverTime(id: id, mechanic: mechanic, overrides: overrides, metric: metric)
            }
        }
        .onChange(of: mechanic.outcomes.map(\.name)) { focus = nil }
        .coachMark(.designTools)
        // Lessons about one tool open it.
        .onChange(of: model.currentMark, initial: true) {
            switch model.currentMark {
            case .designTools: tool = .grid
            case .targetsTool: tool = .targets
            case .raceClocks: tool = .overTime
            default: break
            }
        }
    }

    private var focusPicker: some View {
        Menu {
            Button("Average result") { focus = .average }
            if !mechanic.outcomes.isEmpty {
                Section("Chance of any of") {
                    ForEach(mechanic.outcomes, id: \.name) { outcome in
                        let on = { if case .outcomes(let s) = metric { s.contains(outcome.name) } else { false } }()
                        Button(outcome.name, systemImage: on ? "checkmark.circle.fill" : "circle") { toggle(outcome.name) }
                    }
                }
            }
        } label: {
            HStack(spacing: 6) {
                Text("Measuring").foregroundStyle(Theme.mist)
                Text(label).foregroundStyle(Theme.cyan).bold().lineLimit(2)
                Image(systemName: "chevron.up.chevron.down").font(.caption2).foregroundStyle(Theme.cyan)
            }
            .multilineTextAlignment(.leading)
        }
        .menuActionDismissBehavior(.disabled)
    }

    private var label: String {
        switch metric {
        case .average: "the average result"
        case .outcomes(let names): mechanic.outcomes.map(\.name).filter(names.contains).joined(separator: " or ")
        }
    }

    private func toggle(_ name: String) {
        var names: Set<String> = if case .outcomes(let s) = metric { s } else { [] }
        if names.contains(name) { names.remove(name) } else { names.insert(name) }
        focus = names.isEmpty ? .average : .outcomes(names)
    }

    private var targets: Binding<[DesignTarget]> {
        Binding {
            model.mechanicIndex(id).map { model.systems[$0.system].mechanics[$0.mechanic].targets } ?? []
        } set: { new in
            if let i = model.mechanicIndex(id) { model.systems[i.system].mechanics[i.mechanic].targets = new }
        }
    }
}

// MARK: - Feel

/// How swingy the mechanic is, and what one step of each param is worth.
private struct FeelRow: View {
    let mechanic: Mechanic
    let overrides: [String: Int]
    let metric: Metric
    @State private var feel: (spread: Double, steps: [(String, Double)])?

    private struct Inputs: Hashable { let m: Mechanic; let o: [String: Int]; let metric: Metric }

    var body: some View {
        FlowLayout(spacing: 8) {
            if let feel {
                chip("Spread", "±" + feel.spread.formatted(.number.precision(.fractionLength(1))))
                ForEach(feel.steps, id: \.0) { name, delta in
                    chip("+1 \(name)", (delta >= 0 ? "+" : "") + (metric == .average
                        ? delta.formatted(.number.precision(.fractionLength(1)))
                        : (delta * 100).formatted(.number.precision(.fractionLength(1))) + " pts"))
                }
            }
        }
        .task(id: Inputs(m: mechanic, o: overrides, metric: metric)) {
            let values = mechanic.paramValues(overrides)
            let steps = mechanic.params.map { [$0.name: min(values[$0.name]! + 1, $0.range.upperBound)] }
            guard let results = await Engine.sweep(mechanic, base: overrides, settings: [[:]] + steps),
                  let base = results.first ?? nil else { return }
            let current = metric.value(base, mechanic)
            feel = (base.result.standardDeviation,
                    zip(mechanic.params, results.dropFirst()).compactMap { p, r in
                        r.map { (p.name, metric.value($0, mechanic) - current) }
                    })
        }
    }

    private func chip(_ label: String, _ value: String) -> some View {
        HStack(spacing: 6) {
            Text(label).foregroundStyle(Theme.mist)
            Text(value).bold().monospacedDigit().foregroundStyle(Theme.moon)
        }
        .font(.footnote)
        .padding(.horizontal, 10)
        .frame(minHeight: 30)
        .background(Theme.dusk, in: Capsule())
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Odds grid

/// Up to this many values per axis; longer ranges are sampled evenly.
private func sample(_ range: ClosedRange<Int>, max count: Int) -> [Int] {
    let step = Int((Double(range.count) / Double(count)).rounded(.up))
    return Array(stride(from: range.lowerBound, through: range.upperBound, by: Swift.max(1, step)))
}

private struct OddsGrid: View {
    let mechanic: Mechanic
    let overrides: [String: Int]
    let metric: Metric
    let targets: [DesignTarget]

    @State private var rowParam: String?
    @State private var columnParam: String?
    @State private var cells: [[Double?]] = []

    private struct Inputs: Hashable { let m: Mechanic; let o: [String: Int]; let metric: Metric; let r: String?; let c: String? }

    private var row: Mechanic.Param? { mechanic.params.first { $0.name == (rowParam ?? mechanic.params.first?.name) } }
    private var column: Mechanic.Param? {
        let name = columnParam ?? mechanic.params.dropFirst().first?.name
        return mechanic.params.first { $0.name == name && $0.name != row?.name }
    }
    private var rowValues: [Int] { row.map { sample($0.range, max: 21) } ?? [] }
    private var columnValues: [Int?] { column.map { sample($0.range, max: 13) } ?? [nil] }

    var body: some View {
        if mechanic.params.isEmpty {
            Text("Add a param, like a bonus or a difficulty, to see how the odds change with it.")
                .foregroundStyle(Theme.mist)
        } else {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    OptionPicker(selection: Binding { row?.name ?? "" } set: { rowParam = $0 },
                                 options: mechanic.params.map(\.name), title: { "Rows: \($0)" }, tint: Theme.violet)
                    OptionPicker(selection: Binding { column?.name } set: { columnParam = $0 ?? "" },
                                 options: [nil] + mechanic.params.map(\.name).filter { $0 != row?.name },
                                 title: { $0.map { "Columns: \($0)" } ?? "No columns" }, tint: Theme.violet)
                }
                ScrollView(.horizontal) { table }
            }
            .task(id: Inputs(m: mechanic, o: overrides, metric: metric, r: row?.name, c: column?.name)) {
                guard let row else { return }
                let settings = rowValues.flatMap { r in
                    columnValues.map { c in
                        var s = [row.name: r]
                        if let c, let column { s[column.name] = c }
                        return s
                    }
                }
                guard let results = await Engine.sweep(mechanic, base: overrides, settings: settings) else { return }
                let width = columnValues.count
                cells = rowValues.indices.map { i in
                    (0..<width).map { j in results[i * width + j].map { metric.value($0, mechanic) } }
                }
            }
        }
    }

    private var table: some View {
        let range = valueRange
        return Grid(horizontalSpacing: 3, verticalSpacing: 3) {
            GridRow {
                Text(row?.name ?? "").foregroundStyle(Theme.violet).font(.caption.bold())
                ForEach(columnValues.indices, id: \.self) { j in
                    Text(columnValues[j].map(String.init) ?? metricTitle)
                        .font(.caption.bold().monospacedDigit())
                        .foregroundStyle(Theme.violet)
                }
            }
            ForEach(rowValues.indices, id: \.self) { i in
                GridRow {
                    Text("\(rowValues[i])").font(.caption.bold().monospacedDigit()).foregroundStyle(Theme.violet)
                    ForEach(columnValues.indices, id: \.self) { j in
                        cell(i < cells.count && j < cells[i].count ? cells[i][j] : nil, range: range,
                             mark: mark(row: rowValues[i], column: columnValues[j]))
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }

    private var metricTitle: String { metric == .average ? "Average" : "Chance" }

    /// Percentages shade on a fixed 0–100% scale; averages shade across what's shown.
    private var valueRange: ClosedRange<Double> {
        guard metric == .average else { return 0...1 }
        let all = cells.flatMap { $0 }.compactMap { $0 }
        return (all.min() ?? 0)...max((all.max() ?? 1), (all.min() ?? 0) + 1e-9)
    }

    private func cell(_ value: Double?, range: ClosedRange<Double>, mark: Bool?) -> some View {
        let t = value.map { ($0 - range.lowerBound) / (range.upperBound - range.lowerBound) } ?? 0
        return Text(value.map { metric.format($0) } ?? "…")
            .font(.caption.monospacedDigit().bold())
            .foregroundStyle(t > 0.55 ? Theme.night : Theme.moon)
            .frame(minWidth: 52, minHeight: 28)
            .background(Theme.mint.opacity(0.08 + 0.92 * t), in: RoundedRectangle(cornerRadius: 6))
            .overlay {
                if let mark {
                    RoundedRectangle(cornerRadius: 6).stroke(mark ? Theme.mint : Theme.rose, lineWidth: 2.5)
                }
            }
    }

    /// Cells a design target speaks to get a ring: mint if it passes, rose if not.
    private func mark(row r: Int, column c: Int?) -> Bool? {
        guard case .outcomes(let names) = metric, let row else { return nil }
        for target in targets where Set(target.outcomes) == names {
            let keys = Set(target.params.keys).intersection(mechanic.params.map(\.name))
            let gridKeys = Set([row.name] + (column.map { [$0.name] } ?? []))
            guard keys.isSubset(of: gridKeys), target.params[row.name] == r,
                  column.map({ target.params[$0.name] == c }) ?? true else { continue }
            guard let i = rowValues.firstIndex(of: r), let j = columnValues.firstIndex(of: c),
                  i < cells.count, j < cells[i].count, let v = cells[i][j] else { return nil }
            return target.accepts(v)
        }
        return nil
    }
}

// MARK: - Solve

private struct SolveFor: View {
    let mechanic: Mechanic
    let overrides: [String: Int]
    let metric: Metric
    let setParam: (String, Int) -> Void

    @State private var paramName: String?
    @State private var desired = 0.65
    @State private var curve: [(value: Int, metric: Double)] = []

    private struct Inputs: Hashable { let m: Mechanic; let o: [String: Int]; let metric: Metric; let p: String? }

    private var param: Mechanic.Param? { mechanic.params.first { $0.name == (paramName ?? mechanic.params.last?.name) } }
    private var isChance: Bool { metric != .average }

    var body: some View {
        if mechanic.params.isEmpty {
            Text("Add a param to solve for.").foregroundStyle(Theme.mist)
        } else {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Find").foregroundStyle(Theme.mist)
                    OptionPicker(selection: Binding { param?.name ?? "" } set: { paramName = $0 },
                                 options: mechanic.params.map(\.name), title: { $0 }, tint: Theme.violet)
                    Text(isChance ? "for a chance of" : "for an average of").foregroundStyle(Theme.mist)
                }
                HStack {
                    Slider(value: $desired, in: desiredRange, step: isChance ? 0.05 : 0.5).tint(Theme.cyan)
                    Text(metric.format(desired)).bold().monospacedDigit().foregroundStyle(Theme.moon)
                }
                if let best, let param {
                    HStack {
                        Text("Set \(param.name) to \(best.value): \(metric.format(best.metric)).")
                            .foregroundStyle(Theme.moon)
                        Spacer()
                        Button("Use") { setParam(param.name, best.value) }
                            .buttonStyle(.bordered)
                            .tint(Theme.cyan)
                            .disabled(param.value == best.value)
                    }
                    chart(param, best)
                }
            }
            .onChange(of: metric) { desired = isChance ? 0.65 : (curve.map(\.metric).max() ?? 10) / 2 }
            .task(id: Inputs(m: mechanic, o: overrides, metric: metric, p: param?.name)) {
                guard let param else { return }
                let values = sample(param.range, max: 80)
                guard let results = await Engine.sweep(mechanic, base: overrides, settings: values.map { [param.name: $0] })
                else { return }
                curve = zip(values, results).compactMap { v, r in r.map { (v, metric.value($0, mechanic)) } }
            }
        }
    }

    private var desiredRange: ClosedRange<Double> {
        guard !isChance else { return 0.05...0.95 }
        let values = curve.map(\.metric)
        return (values.min() ?? 0)...max((values.max() ?? 1), (values.min() ?? 0) + 1)
    }

    private var best: (value: Int, metric: Double)? {
        curve.min { abs($0.metric - desired) < abs($1.metric - desired) }
    }

    /// How the focus changes across the param: the progression curve.
    private func chart(_ param: Mechanic.Param, _ best: (value: Int, metric: Double)) -> some View {
        Chart {
            ForEach(curve, id: \.value) { point in
                LineMark(x: .value(param.name, point.value), y: .value("Focus", point.metric))
                    .foregroundStyle(Theme.curve)
                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .interpolationMethod(.monotone)
            }
            RuleMark(y: .value("Wanted", desired))
                .foregroundStyle(Theme.mist.opacity(0.6))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
            PointMark(x: .value(param.name, best.value), y: .value("Focus", best.metric))
                .foregroundStyle(Theme.amber)
                .symbolSize(90)
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                AxisGridLine().foregroundStyle(Theme.haze.opacity(0.5))
                AxisValueLabel { Text(metric.format(value.as(Double.self) ?? 0)) }.foregroundStyle(Theme.mist)
            }
        }
        .chartXAxis { AxisMarks { AxisValueLabel().foregroundStyle(Theme.mist) } }
        .chartXAxisLabel(param.name)
        .frame(height: 180)
        .accessibilityLabel("How the measured value changes with \(param.name)")
    }
}

// MARK: - Targets

private struct TargetsList: View {
    let mechanic: Mechanic
    let overrides: [String: Int]
    let metric: Metric
    @Binding var targets: [DesignTarget]
    @State private var actual: [DesignTarget.ID: Double] = [:]

    private struct Inputs: Hashable { let m: Mechanic; let t: [DesignTarget] }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Say what the mechanic should do, and Dicey checks it every time you change something.")
                .font(.footnote)
                .foregroundStyle(Theme.mist)
            ForEach($targets) { $target in row($target) }
            Button("Add a target for what’s measured", systemImage: "plus") { addTarget() }
                .foregroundStyle(Theme.cyan)
                .disabled(metric == .average)
            if metric == .average {
                Text("Measure one or more outcomes to set a target.").font(.footnote).foregroundStyle(Theme.mist)
            }
        }
        .coachMark(.targetsTool)
        .task(id: Inputs(m: mechanic, t: targets)) {
            let settings = targets.map(\.params)
            guard let results = await Engine.sweep(mechanic, base: [:], settings: settings) else { return }
            actual = Dictionary(uniqueKeysWithValues: zip(targets, results).compactMap { t, r in
                r.map { (t.id, Metric.outcomes(Set(t.outcomes)).value($0, mechanic)) }
            })
        }
    }

    private func row(_ target: Binding<DesignTarget>) -> some View {
        let t = target.wrappedValue
        let value = actual[t.id]
        let passes = value.map(t.accepts)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Image(systemName: passes == true ? "checkmark.circle.fill" : passes == false ? "xmark.circle.fill" : "circle")
                    .foregroundStyle(passes == true ? Theme.mint : passes == false ? Theme.rose : Theme.mist)
                Text(t.outcomes.joined(separator: " or ")).bold().foregroundStyle(Theme.moon)
                Spacer()
                Text(value?.percent ?? "…").bold().monospacedDigit()
                    .foregroundStyle(passes == false ? Theme.rose : Theme.moon)
                Button("Delete target", systemImage: "trash", role: .destructive) {
                    targets.removeAll { $0.id == t.id }
                }
                .labelStyle(.iconOnly)
                .foregroundStyle(Theme.rose.opacity(0.8))
            }
            .accessibilityElement(children: .combine)
            // Each bound stops at the other, so low never passes high.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 4) { bounds(target) }
                VStack(alignment: .leading, spacing: 4) { bounds(target) }
            }
            if !t.params.isEmpty {
                Text("when " + t.params.sorted { $0.key < $1.key }.map { "\($0.key) = \($0.value)" }.joined(separator: ", "))
                    .font(.footnote)
                    .foregroundStyle(Theme.mist)
            }
        }
        .padding(12)
        .background(Theme.dusk, in: RoundedRectangle(cornerRadius: 14))
    }

    @ViewBuilder
    private func bounds(_ target: Binding<DesignTarget>) -> some View {
        let t = target.wrappedValue
        HStack(spacing: 4) {
            Text("between").foregroundStyle(Theme.mist).fixedSize()
            NumberStepper(value: percent(target.low), range: 0...percentValue(t.high), format: { "\($0)%" })
        }
        HStack(spacing: 4) {
            Text("and").foregroundStyle(Theme.mist).fixedSize()
            NumberStepper(value: percent(target.high), range: percentValue(t.low)...100, format: { "\($0)%" })
        }
    }

    private func percent(_ value: Binding<Double>) -> Binding<Int> {
        Binding { percentValue(value.wrappedValue) } set: { value.wrappedValue = Double($0) / 100 }
    }

    private func percentValue(_ v: Double) -> Int { min(100, max(0, Int((v * 100).rounded()))) }

    /// A new target around today's value, at the param values being tried.
    private func addTarget() {
        guard case .outcomes(let names) = metric else { return }
        let ordered = mechanic.outcomes.map(\.name).filter(names.contains)
        let current = Engine.calculate(mechanic, params: overrides).map { metric.value($0, mechanic) } ?? 0.5
        // Start with a band 10 points wide around today's value, on whole 5% steps.
        let low = max(0, ((current - 0.05) * 20).rounded(.down) / 20)
        targets.append(DesignTarget(outcomes: ordered, low: low, high: min(1, low + 0.1),
                                    params: mechanic.paramValues(overrides)))
    }
}

// MARK: - Compare

/// This mechanic beside others in its system, at the same param values where names match.
private struct VariantCompare: View {
    @Environment(AppModel.self) private var model
    let id: SavedMechanic.ID
    let mechanic: Mechanic
    let overrides: [String: Int]
    let metric: Metric
    @State private var results: [SavedMechanic.ID: MechanicResult] = [:]

    private var siblings: [SavedMechanic] {
        model.mechanicIndex(id).map { model.systems[$0.system].mechanics } ?? []
    }
    private var shown: [SavedMechanic] { siblings.filter { $0.id == id || $0.isCompared } }

    private struct Inputs: Hashable { let texts: [String]; let m: Mechanic; let o: [String: Int] }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Chart {
                ForEach(Array(shown.enumerated()), id: \.element.id) { i, saved in
                    if let r = results[saved.id] {
                        ForEach(r.result.outcomes, id: \.value) { o in
                            LineMark(x: .value("Result", o.value), y: .value("Chance", o.p),
                                     series: .value("Mechanic", saved.id.uuidString))
                                .foregroundStyle(Theme.series[i % Theme.series.count])
                                .interpolationMethod(.monotone)
                                .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                        }
                    }
                }
            }
            .diceyAxes()
            .frame(height: 200)

            ForEach(Array(siblings.enumerated()), id: \.element.id) { _, saved in
                let index = shown.firstIndex { $0.id == saved.id }
                HStack(spacing: 10) {
                    Button {
                        toggle(saved.id)
                    } label: {
                        Circle()
                            .strokeBorder(index.map { Theme.series[$0 % Theme.series.count] } ?? Theme.haze, lineWidth: 2)
                            .background(Circle().fill(index.map { Theme.series[$0 % Theme.series.count] } ?? .clear))
                            .frame(width: 20, height: 20)
                            .frame(width: 40, height: 40)
                    }
                    .disabled(saved.id == id)
                    .accessibilityLabel(index == nil ? "Compare \(saved.name)" : "Stop comparing \(saved.name)")
                    Text(saved.name + (saved.id == id ? " (open)" : "")).foregroundStyle(Theme.moon)
                    Spacer()
                    if let r = results[saved.id], let m = saved.mechanic ?? (saved.id == id ? mechanic : nil) {
                        Text(value(r, m)).bold().monospacedDigit().foregroundStyle(Theme.moon)
                    }
                }
            }
        }
        .task(id: Inputs(texts: shown.map(\.text), m: mechanic, o: overrides)) {
            var out: [SavedMechanic.ID: MechanicResult] = [:]
            for saved in shown {
                let m = saved.id == id ? mechanic : saved.mechanic
                guard let m else { continue }
                let params = overrides.filter { key, _ in m.params.contains { $0.name == key } }
                if let r = await Engine.evaluate(m, params: params) { out[saved.id] = r }
                if Task.isCancelled { return }
            }
            results = out
        }
    }

    /// The focus where this mechanic has those outcomes, otherwise its average.
    private func value(_ r: MechanicResult, _ m: Mechanic) -> String {
        if case .outcomes(let names) = metric, m.outcomes.contains(where: { names.contains($0.name) }) {
            return metric.format(metric.value(r, m))
        }
        return "avg " + Metric.average.format(r.result.mean)
    }

    private func toggle(_ other: SavedMechanic.ID) {
        if let i = model.mechanicIndex(other) { model.systems[i.system].mechanics[i.mechanic].isCompared.toggle() }
    }
}

// MARK: - Over time

/// Many rolls of the same mechanic: how often the focus comes up out of N,
/// and races between a progress clock and a danger clock.
private struct OverTime: View {
    @Environment(AppModel.self) private var model
    let id: SavedMechanic.ID
    let mechanic: Mechanic
    let overrides: [String: Int]
    let metric: Metric

    @State private var showsRace = false
    @State private var result: MechanicResult?
    @State private var rolls = 5
    @State private var needed = 3

    private struct Inputs: Hashable { let m: Mechanic; let o: [String: Int] }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("Question", selection: $showsRace) {
                Text("Out of N rolls").tag(false)
                Text("Race the clocks").tag(true)
            }
            .pickerStyle(.segmented)

            if mechanic.outcomes.isEmpty {
                Text("Add outcomes to count them over many rolls.").foregroundStyle(Theme.mist)
            } else if let result {
                if showsRace { race(result) } else { outOf(result) }
            } else {
                ProgressView().tint(Theme.mist)
            }
        }
        .coachMark(.raceClocks)
        .onChange(of: model.currentMark, initial: true) { if model.currentMark == .raceClocks { showsRace = true } }
        .task(id: Inputs(m: mechanic, o: overrides)) {
            if let r = await Engine.evaluate(mechanic, params: overrides) { result = r }
        }
    }

    // MARK: Out of N

    @ViewBuilder
    private func outOf(_ r: MechanicResult) -> some View {
        if case .outcomes = metric {
            let p = metric.value(r, mechanic)
            let counts = RaceMath.binomial(rolls, p)
            let atLeast = counts.suffix(from: min(needed, counts.count)).reduce(0, +)
            HStack(spacing: 4) {
                Text("At least").foregroundStyle(Theme.mist)
                NumberStepper(value: $needed, range: 0...rolls)
                Text("in").foregroundStyle(Theme.mist)
                NumberStepper(value: $rolls, range: 1...50)
                Text("rolls").foregroundStyle(Theme.mist)
            }
            .onChange(of: rolls) { needed = min(needed, rolls) }
            let figure = Text(atLeast.percent).font(.figure).foregroundStyle(Theme.mint)
            Text("\(figure) chance")
                .font(.system(.title3, weight: .semibold))
                .foregroundStyle(Theme.moon)
            Chart(Array(counts.enumerated()), id: \.offset) { k, chance in
                BarMark(x: .value("Times", k), y: .value("Chance", chance))
                    .foregroundStyle(k >= needed ? Theme.mint : Theme.haze)
                    .cornerRadius(2)
            }
            .diceyAxes()
            .chartXAxisLabel("Times it comes up")
            .frame(height: 160)
            .accessibilityLabel("How many times the measured outcomes come up")
        } else {
            Text("Measure one or more outcomes to count them.").foregroundStyle(Theme.mist)
        }
    }

    // MARK: Race

    @ViewBuilder
    private func race(_ r: MechanicResult) -> some View {
        let setup = raceSetup.wrappedValue
        let outcome = RaceMath.race(setup, outcomes: zip(mechanic.outcomes, r.outcomeChances).map { ($0.name, $1) })
        Text("Roll until a clock fills. Progress is the goal; danger is what goes wrong first. If one roll fills both, progress counts first.")
            .font(.footnote)
            .foregroundStyle(Theme.mist)

        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 0) {
                Text(outcome.progressWins.percent).font(.figure).foregroundStyle(Theme.mint)
                Text("Progress fills first").font(.subheadline.bold()).foregroundStyle(Theme.moon)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 0) {
                Text(outcome.dangerWins.percent).font(.figure).foregroundStyle(Theme.rose)
                Text("Danger fills first").font(.subheadline.bold()).foregroundStyle(Theme.moon)
            }
        }
        .accessibilityElement(children: .combine)
        if let typical = outcome.endsOnRoll.step(reaching: 0.5) {
            let late = outcome.endsOnRoll.step(reaching: 0.9).map { ", and 9 in 10 by roll \($0)" } ?? ""
            Text("Usually over by roll \(typical)\(late).").foregroundStyle(Theme.mist)
        }
        if outcome.unfinished > 0.0005 {
            Text("\(outcome.unfinished.percent) are still going after \(RaceMath.maxRolls) rolls.").foregroundStyle(Theme.mist)
        }

        SettingRow(title: "Progress clock", detail: "Segments to fill") {
            NumberStepper(value: raceSetup.progress, range: 1...20, tint: Theme.mint)
        }
        SettingRow(title: "Danger clock", detail: "Segments to fill") {
            NumberStepper(value: raceSetup.danger, range: 1...20, tint: Theme.rose)
        }
        HStack {
            Text("Each roll adds").font(.footnote).foregroundStyle(Theme.mist)
            Spacer()
            Text("Progress").font(.footnote.bold()).foregroundStyle(Theme.mint).frame(width: 116)
            Text("Danger").font(.footnote.bold()).foregroundStyle(Theme.rose).frame(width: 116)
        }
        .padding(.top, 8)
        ForEach(mechanic.outcomes, id: \.name) { o in
            let ticks = Binding { raceSetup.wrappedValue.ticks[o.name] ?? .init() } set: { raceSetup.wrappedValue.ticks[o.name] = $0 }
            SettingRow(title: o.name) {
                HStack(spacing: 4) {
                    NumberStepper(value: ticks.progress, range: 0...10, format: { "+\($0)" }, tint: Theme.mint)
                        .accessibilityLabel("Progress for \(o.name)")
                    NumberStepper(value: ticks.danger, range: 0...10, format: { "+\($0)" }, tint: Theme.rose)
                        .accessibilityLabel("Danger for \(o.name)")
                }
            }
        }
    }

    /// The race saved with this mechanic, starting from its successes and failures.
    private var raceSetup: Binding<RaceSetup> {
        Binding {
            model.mechanicIndex(id).flatMap { model.systems[$0.system].mechanics[$0.mechanic].race }
                ?? .starting(for: mechanic)
        } set: { new in
            if let i = model.mechanicIndex(id) { model.systems[i.system].mechanics[i.mechanic].race = new }
        }
    }
}
