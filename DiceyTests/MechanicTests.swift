//
//  MechanicTests.swift
//  DiceyTests
//
//  The mechanic language and the general engine: every template must parse,
//  survive a round trip through text, and agree with the real roller.
//

import Foundation
import Testing
@testable import Dicey

private func mechanic(_ text: String) throws -> Mechanic {
    try Notation.parseMechanic(text)
}

private func exact(_ m: Mechanic, _ params: [String: Int] = [:]) throws -> MechanicResult {
    let program = try #require(Program(m, params: params))
    return try #require(Engine.exact(program))
}

@Suite("Mechanic language")
struct MechanicLanguageTests {
    @Test(arguments: Template.all.map(\.name))
    func templateRoundTrips(_ name: String) throws {
        let template = try #require(Template.all.first { $0.name == name })
        let parsed = try mechanic(template.text)
        #expect(try mechanic(Notation.format(parsed)) == parsed)
        #expect(parsed.issues.isEmpty)
    }

    @Test func quickRollIsAMechanic() throws {
        let m = try mechanic("2d20kh1+5 >= 15")
        #expect(m.pools.count == 1 && m.outcomes.map(\.name) == ["Success", "Miss"])
        #expect(abs(try exact(m).outcomeChances[0] - (1 - 0.45 * 0.45)) < 1e-12)
    }

    @Test func expressionsKeepTheirShape() throws {
        let m = try mechanic("a = 1d6\nb = 1d6\nr = a - (b - 1) * 2 + -3\ns = -(a + b) + max(a, b, 2) + abs(a - b)")
        #expect(try mechanic(Notation.format(m)) == m)
    }

    @Test func commentsAndCaseAreForgiven() throws {
        let m = try mechanic("# a comment\nPARAM Skill = 3 IN 1...6\nPool = (skill)D6\nHit: COUNT(pool >= 5) >= 1\nMiss: Otherwise")
        #expect(m.params.first?.name == "skill")
        #expect(m.outcomes.map(\.name) == ["Hit", "Miss"])
    }

    @Test(arguments: [
        ("x = 2d6 + 3", 1, "Pools hold dice only"),
        ("a = 1d6\nb = c + 1", 2, "isn’t defined"),
        ("p = 1d6\nsum = p", 2, "reserved"),
        ("p = 1d6\np = 1d8", 2, "already defined"),
        ("param x = 50 in 1...10\np = 1d6", 1, "inside its range"),
        ("p = 1d6\nr = 2d6 + p", 2, "Pools hold dice only"),
        ("p = (n)d6", 1, "isn’t a param"),
        ("p = 1d6\nr = highest(q)", 2, "reads a pool"),
        ("p = 1d6\nHit: p", 2, "Compare two things"),
        ("p = 1d6\nHit: p >= 3\nHit: p >= 5", 3, "already an outcome"),
    ])
    func errorsPointAtTheLine(_ text: String, _ line: Int, _ fragment: String) {
        do {
            _ = try Notation.parseMechanic(text)
            Issue.record("Accepted: \(text)")
        } catch {
            #expect(error.line == line)
            #expect(error.message.contains(fragment), "\(error.message)")
        }
    }
}

@Suite("Mechanic engine")
struct MechanicEngineTests {
    @Test func dualityCriticalIsOneInTwelve() throws {
        let m = try mechanic(Template.all[0].text)
        #expect(abs(try exact(m).outcomeChances[0] - 1.0 / 12) < 1e-12)
        #expect(abs(try exact(m).outcomeChances.reduce(0, +) - 1) < 1e-12)
    }

    @Test func netSuccessesByHand() throws {
        // One d10: success 3/10, botch (a 1) 1/10.
        let m = try mechanic("pool = 1d10\nnet = count(pool >= 8) - count(pool == 1)\nBotch: net < 0\nSuccess: net > 0\nFailure: otherwise")
        let r = try exact(m)
        #expect(abs(r.outcomeChances[0] - 0.1) < 1e-12)
        #expect(abs(r.outcomeChances[1] - 0.3) < 1e-12)
    }

    @Test func setWidthByHand() throws {
        // Two d6 match one time in six.
        let r = try exact(try mechanic("pool = 2d6\nresult = width(pool)"))
        #expect(abs(r.result.p(2) - 1.0 / 6) < 1e-12)
    }

    @Test func fastAndGeneralPathsAgree() throws {
        // `sum` goes through convolution; `highest(p, 4)` of four dice is the same
        // number but forces the general path.
        let a = try exact(try mechanic("p = 4d6\nresult = p")).result
        let b = try exact(try mechanic("p = 4d6\nresult = highest(p, 4)")).result
        for v in a.visibleRange { #expect(abs(a.p(v) - b.p(v)) < 1e-12) }
        // Exploding into extra dice or into the same die gives the same sum.
        let c = try exact(try mechanic("p = 3d6x\nresult = p")).result
        let d = try exact(try mechanic("p = 3d6!!\nresult = p")).result
        for v in c.visibleRange { #expect(abs(c.p(v) - d.p(v)) < 1e-9) }
    }

    @Test func dropCountsDiceBeforeExplosions() throws {
        let a = try exact(try mechanic("p = 4d6dl1\nresult = p")).result
        let b = try exact(try mechanic("p = 4d6kh3\nresult = p")).result
        // Same answer; summing order can differ in the last bit, so allow for rounding.
        #expect(a.lowest == b.lowest && a.probabilities.count == b.probabilities.count)
        for (x, y) in zip(a.probabilities, b.probabilities) { #expect(abs(x - y) < 1e-12) }
    }

    @Test func hugePoolsFallBackToSimulation() throws {
        let m = try mechanic("pool = 20d10\nresult = width(pool)")
        let program = try #require(Program(m))
        #expect(Engine.exact(program) == nil)
        #expect(Engine.calculate(m)?.isExact == false)
    }

    @Test func gridMatchesSingleEvaluations() throws {
        let m = try mechanic(Template.all[0].text)
        let cache = PoolCache()
        for bonus in [-2, 4] {
            for dc in [8, 15] {
                let params = ["bonus": bonus, "dc": dc]
                let swept = try #require(Engine.calculate(m, params: params, cache: cache))
                let alone = try exact(m, params)
                for (x, y) in zip(swept.outcomeChances, alone.outcomeChances) { #expect(abs(x - y) < 1e-12) }
            }
        }
    }

    @Test func metricsAndSweeps() async throws {
        let m = try mechanic(Template.all.first { $0.name == "Highest die with criticals" }!.text)
        // Successes are everything before Failure.
        #expect(Metric.defaultFocus(m) == .outcomes(["Critical", "Full success", "Partial success"]))
        let results = try #require(await Engine.sweep(m, base: [:], settings: (1...4).map { ["rating": $0] }))
        // Any success = the highest of n d6 is 4+, so 1 − (1/2)ⁿ.
        for (n, r) in zip(1..., results) {
            let r = try #require(r)
            #expect(abs(Metric.defaultFocus(m).value(r, m) - (1 - pow(0.5, Double(n)))) < 1e-12)
        }
        #expect(Metric.defaultFocus(try mechanic("p = 2d6\nresult = p")) == .average)
    }

    @Test func paramSizedPools() throws {
        let m = try mechanic(Template.all.first { $0.name == "Highest die with criticals" }!.text)
        // With one die: 1/6 full success, no criticals.
        let r = try exact(m, ["rating": 1])
        #expect(r.outcomeChances[0] == 0)
        #expect(abs(r.outcomeChances[1] - 1.0 / 6) < 1e-12)
    }

    nonisolated static let cases = Template.all.map(\.text) + [
        "p = 3d6xkh2\nresult = p",
        "p = 2d6!!kh1\nresult = p",
        "p = 4d6x\nresult = lowest(p, 2) + highest(p)",
        "p = 6d6\nresult = width(p) * 10 + height(p)",
        "p = 5d{-1,0,0,1,2}\nresult = p",
        "p = 4d6rr<=2kl2\nresult = p",
        "a = 1d8\nb = 2d6cs>=5\nresult = a * b - min(a, 3)",
    ]

    @Test(arguments: cases)
    func agreesWithTheRoller(_ text: String) throws {
        let m = try mechanic(text)
        let program = try #require(Program(m))
        let r = try exact(m)
        var rng = SplitMix64(state: 11)
        let rolls = 40_000
        var results: [Int: Int] = [:]
        var outcomes = Array(repeating: 0, count: program.outcomeCount)
        for _ in 0..<rolls {
            let roll = Roller.roll(program, using: &rng)
            results[roll.result, default: 0] += 1
            if let o = roll.outcome { outcomes[o] += 1 }
        }
        for v in r.result.visibleRange {
            #expect(abs(Double(results[v] ?? 0) / Double(rolls) - r.result.p(v)) < 0.015, "\(v)")
        }
        for (i, count) in outcomes.enumerated() {
            #expect(abs(Double(count) / Double(rolls) - r.outcomeChances[i]) < 0.015, "outcome \(i)")
        }
    }
}
