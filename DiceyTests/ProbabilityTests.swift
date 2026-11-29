//
//  ProbabilityTests.swift
//  DiceyTests
//
//  The exact calculator is checked two ways: against values worked out by hand,
//  and against the real roller, so the odds always describe the dice the app rolls.
//

import Foundation
import Testing
@testable import Dicey

private func config(_ notation: String) -> RollConfig {
    try! Notation.parse(notation)
}

private func exact(_ notation: String) -> Distribution {
    Engine.exact(Program(config(notation).mechanic)!)!.result
}

/// A seeded generator so roller-based tests give the same answer every run.
struct SplitMix64: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

@Suite("Known values")
struct KnownValues {
    @Test func abilityScores() {
        #expect(abs(exact("4d6kh3").mean - 12.2446) < 0.0001)
    }

    @Test func advantage() {
        // P(max of 2d20 ≥ 11) = 1 − (10/20)²
        #expect(abs(exact("2d20kh1").chance(.atLeast, 11) - 0.75) < 1e-12)
        #expect(abs(exact("2d20kl1").chance(.atLeast, 11) - 0.25) < 1e-12)
    }

    @Test func fate() {
        let d = exact("4dF")
        #expect(abs(d.p(0) - 19.0 / 81) < 1e-12)
        #expect(d.lowest == -4 && d.highest == 4)
    }

    @Test func rerollOnceAndAlways() {
        // Reroll 1–2 once: 4/6 keep (mean 4.5), 2/6 reroll (mean 3.5).
        #expect(abs(exact("1d6r<=2").mean - (4.0 / 6 * 4.5 + 2.0 / 6 * 3.5)) < 1e-12)
        // Reroll until above 2: uniform over 3–6.
        #expect(abs(exact("1d6rr<=2").mean - 4.5) < 1e-12)
    }

    @Test func explodingD6() {
        // Mean of a d6 exploding up to ten times: 3.5 × (1 − (1/6)¹¹) / (1 − 1/6)
        let expected = 3.5 * (1 - pow(1.0 / 6, 11)) / (5.0 / 6)
        #expect(abs(exact("1d6x").mean - expected) < 1e-9)
    }

    @Test func successPool() {
        // Each d6 succeeds on 5+ with p = 1/3; six dice average two successes.
        #expect(abs(exact("6d6cs>=5").mean - 2) < 1e-12)
        // A 10 counts and rolls again: 0.3 + 0.1 × (0.3 + 0.1 × …) ≈ 1/3 per die.
        #expect(abs(exact("1d10x>=10cs>=8").mean - 1.0 / 3) < 1e-9)
    }

    @Test func modifierShiftsEverything() {
        let d = exact("2d6+3")
        #expect(d.lowest == 5 && d.highest == 15)
        #expect(abs(d.mean - 10) < 1e-12)
    }

    @Test func probabilitiesSumToOne() {
        for notation in ["3d8x", "5d6kl2r<=1", "2d4x+1d6", "8d10cs>=7", "1d12+1d8kh1"] {
            #expect(abs(exact(notation).probabilities.reduce(0, +) - 1) < 1e-9, "\(notation)")
        }
    }
}

@Suite("Exact matches the roller")
struct ExactMatchesRoller {
    nonisolated static let pools = ["4d6kh3+2", "2d20kl1", "3d8x", "2d10x>=9kh1", "5d10x>=10cs>=8",
                        "4dF+1", "2d6rr<=2", "1d12+1d8kh1", "3d6dl1", "5d6kl2r<=1", "3d6kh2cs>=4"]

    @Test(arguments: pools)
    func agrees(_ notation: String) {
        let c = config(notation)
        let d = exact(notation)
        var rng = SplitMix64(state: 42)
        let rolls = 40_000
        var counts: [Int: Int] = [:]
        for _ in 0..<rolls { counts[Roller.roll(c, using: &rng).total, default: 0] += 1 }

        // With 40,000 rolls, each observed frequency lands well within 1.5% of the truth.
        for value in d.visibleRange {
            let observed = Double(counts[value] ?? 0) / Double(rolls)
            #expect(abs(observed - d.p(value)) < 0.015, "\(notation) at \(value)")
        }
    }

    @Test func explodingKeepPoolsAreExact() {
        #expect(Engine.calculate(config("10d10xkh5").mechanic)?.isExact == true)
    }
}

@Suite("Roller")
struct RollerTests {
    @Test func keepDropsTheRightDice() {
        var rng = SplitMix64(state: 7)
        for _ in 0..<500 {
            let result = Roller.roll(config("5d6kh2"), using: &rng)
            let kept = result.dice.filter { !$0.isDropped }
            #expect(kept.count == 2)
            let lowestKept = kept.map(\.value).min()!
            #expect(result.dice.filter(\.isDropped).allSatisfy { $0.value <= lowestKept })
            #expect(result.total == kept.reduce(0) { $0 + $1.value })
        }
    }

    @Test func rerollUntilHigherNeverLeavesALowRoll() {
        var rng = SplitMix64(state: 9)
        for _ in 0..<500 {
            #expect(Roller.roll(config("4d6rr<=3"), using: &rng).dice.allSatisfy { $0.rolls[0] > 3 })
        }
    }

    @Test func explosionsStopAtTheCap() {
        // A d2 exploding on 2 explodes half the time; the chain must still end.
        var rng = SplitMix64(state: 3)
        for _ in 0..<2_000 {
            #expect(Roller.roll(config("1d2x"), using: &rng).dice.count <= DiceRules.maxExplosions + 1)
            #expect(Roller.roll(config("1d2!!"), using: &rng).dice[0].rolls.count <= DiceRules.maxExplosions + 1)
        }
    }
}

@Suite("Analysis")
struct AnalysisTests {
    @Test func contest() {
        let d20 = exact("1d20")
        let contest = Contest(d20, d20)
        #expect(abs(contest.tie - 0.05) < 1e-12)
        #expect(abs(contest.firstWins(.draw) - 0.475) < 1e-12)
        #expect(abs(contest.firstWins(.first) - 0.525) < 1e-12)
        #expect(abs(contest.secondWins(.second) - 0.525) < 1e-12)
    }

    @Test func targetFinder() {
        // 1d20 ≥ 8 succeeds 65% of the time.
        let found = exact("1d20").target(for: 0.65, .atLeast)
        #expect(found.target == 8)
        #expect(abs(found.chance - 0.65) < 1e-12)
    }

    @Test func percentiles() {
        let d = exact("1d10")
        #expect(d.percentile(0.5) == 5)
        #expect(d.percentile(0.1) == 1)
        #expect(d.percentile(1) == 10)
    }

    @Test func visibleRangeTrimsExplosionTails() {
        let d = exact("1d6x")
        #expect(d.highest == 66)
        #expect(d.visibleRange.upperBound < 30)
    }
}
