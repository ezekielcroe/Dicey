//
//  Distribution.swift
//  Dicey
//
//  A probability distribution over integer results, stored densely:
//  probabilities[i] is the chance of rolling exactly `lowest + i`.
//

import Foundation

nonisolated struct Distribution: Hashable, Sendable {
    let lowest: Int
    let probabilities: [Double]
    /// False when the distribution was estimated by simulation.
    let isExact: Bool
    let mean: Double
    let standardDeviation: Double

    init(lowest: Int, probabilities: [Double], isExact: Bool = true) {
        // Trim zero-probability ends so `lowest`/`highest` are real outcomes.
        let first = probabilities.firstIndex { $0 > 0 } ?? 0
        let last = probabilities.lastIndex { $0 > 0 } ?? 0
        let trimmed = probabilities.isEmpty ? [1] : Array(probabilities[first...last])
        self.lowest = lowest + first
        self.probabilities = trimmed
        self.isExact = isExact

        var mean = 0.0
        for (i, p) in trimmed.enumerated() { mean += Double(self.lowest + i) * p }
        var variance = 0.0
        for (i, p) in trimmed.enumerated() { variance += pow(Double(self.lowest + i) - mean, 2) * p }
        self.mean = mean
        self.standardDeviation = variance.squareRoot()
    }

    init(_ weights: [Int: Double], isExact: Bool = true) {
        let low = weights.keys.min() ?? 0
        let high = weights.keys.max() ?? 0
        let total = weights.values.reduce(0, +)
        var dense = [Double](repeating: 0, count: high - low + 1)
        for (value, w) in weights { dense[value - low] += w / total }
        self.init(lowest: low, probabilities: dense, isExact: isExact)
    }

    static func constant(_ value: Int) -> Distribution {
        Distribution(lowest: value, probabilities: [1])
    }

    var highest: Int { lowest + probabilities.count - 1 }

    func p(_ value: Int) -> Double {
        let i = value - lowest
        return probabilities.indices.contains(i) ? probabilities[i] : 0
    }

    /// Chance that the result satisfies `comparison` against `target`.
    func chance(_ comparison: Comparison, _ target: Int) -> Double {
        var total = 0.0
        for (i, p) in probabilities.enumerated() where comparison.test(lowest + i, against: target) {
            total += p
        }
        return min(total, 1)
    }

    /// Smallest result whose cumulative probability reaches `q` (0…1).
    func percentile(_ q: Double) -> Int {
        var cumulative = 0.0
        for (i, p) in probabilities.enumerated() {
            cumulative += p
            if cumulative >= q - 1e-12 { return lowest + i }
        }
        return highest
    }

    /// The target whose success chance is closest to `desired`, for a goal
    /// of the form "result `comparison` target".
    func target(for desired: Double, _ comparison: Comparison) -> (target: Int, chance: Double) {
        (lowest - 1...highest + 1)
            .map { ($0, chance(comparison, $0)) }
            .min { abs($0.1 - desired) < abs($1.1 - desired) }!
    }

    /// Results worth drawing: drops extreme tails (e.g. ten chained explosions)
    /// that would stretch a chart without a visible bar.
    var visibleRange: ClosedRange<Int> {
        let cutoff = 0.0005
        let first = probabilities.firstIndex { $0 >= cutoff } ?? 0
        let last = probabilities.lastIndex { $0 >= cutoff } ?? probabilities.count - 1
        return (lowest + first)...(lowest + last)
    }

    var outcomes: [(value: Int, p: Double)] {
        visibleRange.map { ($0, p($0)) }
    }

    // MARK: Combining

    /// Distribution of the sum of two independent results.
    func adding(_ other: Distribution) -> Distribution {
        var out = [Double](repeating: 0, count: probabilities.count + other.probabilities.count - 1)
        for (i, a) in probabilities.enumerated() where a > 0 {
            for (j, b) in other.probabilities.enumerated() {
                out[i + j] += a * b
            }
        }
        return Distribution(lowest: lowest + other.lowest, probabilities: out,
                            isExact: isExact && other.isExact)
    }

    func negated() -> Distribution {
        Distribution(lowest: -highest, probabilities: probabilities.reversed(), isExact: isExact)
    }
}
