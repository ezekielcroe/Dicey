//
//  EncounterTests.swift
//  DiceyTests
//
//  Battles, races and "out of N rolls", checked against answers worked out by hand.
//

import Foundation
import Testing
@testable import Dicey

@Suite("Battles")
struct BattleTests {
    @Test func steadyDamageDropsOnSchedule() {
        // 5 damage a round against 12 HP: down on round 3, every time.
        let drops = BattleMath.roundsToDrop(hp: 12, damage: .constant(5))
        #expect(drops == [0, 0, 1])
    }

    @Test func whoeverActsFirstWinsATie() {
        let same = BattleMath.roundsToDrop(hp: 10, damage: .constant(5))
        let (first, second) = BattleMath.winChances(same, same, .first)
        #expect(first == 1 && second == 0)
        let (a, b) = BattleMath.winChances(same, same, .random)
        #expect(abs(a - 0.5) < 1e-12 && abs(b - 0.5) < 1e-12)
    }

    @Test func attackDamageWeighsEachOutcome() throws {
        // +5 against AC 15 hits on a natural 10–19 (half the time) and crits on a 20.
        let attacker = Combatant(name: "A", hp: 10, attack: Combatant.d20Attack, params: ["bonus": 5, "ac": 15],
                                 damage: ["Hit": "4", "Critical hit": "8"])
        let d = try #require(BattleMath.damagePerAttack(attacker))
        #expect(abs(d.mean - (0.5 * 4 + 0.05 * 8)) < 1e-12)
        #expect(abs(d.p(0) - 0.45) < 1e-12)
    }

    @Test func multipleAttacksAddUp() throws {
        var pack = Combatant.foe
        pack.attacks = 3
        let one = try #require(BattleMath.damagePerAttack(pack))
        let round = try #require(BattleMath.damagePerRound(pack))
        #expect(abs(round.mean - 3 * one.mean) < 1e-9)
    }

    @Test func chancesAddUpToOne() throws {
        let r = try #require(BattleMath.calculate(Battle()))
        #expect(abs(r.firstWins + r.secondWins + r.undecided - 1) < 1e-9)
        #expect(r.firstWins > 0 && r.secondWins > 0)
    }
}

@Suite("Saving and sharing battles")
struct EncounterSavingTests {
    @Test @MainActor func encountersSaveUpdateAndSurviveRelaunch() throws {
        let suite = "dicey.tests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let model = AppModel(defaults: defaults)
        var battle = Battle()
        model.save(battle, named: "Ogre ambush")
        battle.second.hp = 60
        model.save(battle, named: "Ogre ambush")     // same name updates
        model.save(Battle(), named: "Warm-up")

        let reopened = AppModel(defaults: defaults)
        #expect(reopened.encounters.map(\.name) == ["Warm-up", "Ogre ambush"])
        #expect(reopened.encounters[1].battle.second.hp == 60)
    }

    @Test func reportHoldsTheResultAndTheSetup() throws {
        let battle = Battle()
        let result = try #require(BattleMath.calculate(battle))
        let report = result.report(battle)
        #expect(report.hasPrefix("Hero vs Ogre\nHero wins \(result.firstWins.percent)"))
        #expect(report.contains("Hero: 30 HP, 1 attack a round (ac 15, bonus 5); damage Critical hit 2d8+3, Hit 1d8+3"))
        #expect(report.contains("Either side may act first."))
    }
}

@Suite("Crash guards")
struct CrashGuardTests {
    @Test func targetsWithCrossedBoundsDoNotCrash() {
        let crossed = DesignTarget(outcomes: ["Hit"], low: 0.8, high: 0.7)
        #expect(!crossed.accepts(0.75))
        #expect(DesignTarget(outcomes: ["Hit"], low: 0.6, high: 0.7).accepts(0.65))
    }

    @Test func aParamReadAsAPoolIsAnIssueNotACrash() {
        // A reading left pointing at a deleted pool, after a param took that name.
        var m = Mechanic(params: [.init(name: "pool", value: 1, range: 0...5)],
                         pools: [.init(name: "dice", groups: [DiceGroup(kind: .standard(6), count: 2)])],
                         readings: [.init(name: "result", expr: .pool("pool", .highest(1)))])
        #expect(!m.issues.isEmpty)
        #expect(Program(m) == nil)
        m.readings[0].expr = .pool("dice", .highest(1))
        #expect(Program(m) != nil)
    }

    @Test func aBrokenAttackGivesNoResultRatherThanHanging() {
        var battle = Battle()
        battle.first.attack = "this isn't dice"
        #expect(BattleMath.calculate(battle) == nil)
    }

    @Test func stepReaching() {
        #expect([0.2, 0.3, 0.5].step(reaching: 0.5) == 2)
        #expect([0.1, 0.1].step(reaching: 0.9) == nil)
    }
}

@Suite("Races")
struct RaceTests {
    @Test func threeBeforeThree() {
        // Three successes before three failures, 60% a roll:
        // Σ C(2+k, k) 0.6³ 0.4ᵏ for k = 0…2.
        let setup = RaceSetup(progress: 3, danger: 3, ticks: ["Hit": .init(progress: 1), "Miss": .init(danger: 1)])
        let r = RaceMath.race(setup, outcomes: [("Hit", 0.6), ("Miss", 0.4)])
        let expected = pow(0.6, 3) * (1 + 3 * 0.4 + 6 * 0.16)
        #expect(abs(r.progressWins - expected) < 1e-12)
        #expect(abs(r.progressWins + r.dangerWins - 1) < 1e-12)
        // It always ends on roll 3, 4 or 5.
        #expect(abs(r.endsOnRoll[2] + r.endsOnRoll[3] + r.endsOnRoll[4] - 1) < 1e-12)
    }

    @Test func outcomesWithoutTicksJustTakeLonger() {
        let setup = RaceSetup(progress: 1, danger: 1, ticks: ["Hit": .init(progress: 1), "Miss": .init(danger: 1)])
        let r = RaceMath.race(setup, outcomes: [("Hit", 0.25), ("Miss", 0.25), ("Nothing", 0.5)])
        #expect(abs(r.progressWins - 0.5) < 1e-9)
    }

    @Test func startingTicksFollowSuccesses() throws {
        let m = try Notation.parseMechanic(Template.all.first { $0.name == "2d6 moves" }!.text)
        let setup = RaceSetup.starting(for: m)
        #expect(setup.ticks["Strong hit"] == .init(progress: 1))
        #expect(setup.ticks["Miss"] == .init(danger: 1))
    }

    @Test func binomial() {
        let b = RaceMath.binomial(4, 0.5)
        #expect(b.count == 5)
        #expect(abs(b[2] - 6.0 / 16) < 1e-12)
        #expect(abs(b.reduce(0, +) - 1) < 1e-12)
        #expect(RaceMath.binomial(3, 1) == [0, 0, 0, 1])
    }
}

@Suite("Saved data from earlier versions")
struct CompatibilityTests {
    @Test func versusWithoutBattleStillLoads() throws {
        let old = #"{"first":{"name":"A","config":"1d20+2"},"second":{"name":"B","config":"1d20"},"tieRule":"Ties are draws"}"#
        let versus = try JSONDecoder().decode(Versus.self, from: Data(old.utf8))
        #expect(versus.first.name == "A" && versus.mode == .contest)
        #expect(versus.battle.first.name == Combatant.hero.name)
    }

    @Test func mechanicWithoutRaceStillLoads() throws {
        let old = #"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","name":"M","text":"p = 1d6","targets":[],"isCompared":false}"#
        let saved = try JSONDecoder().decode(SavedMechanic.self, from: Data(old.utf8))
        #expect(saved.name == "M" && saved.race == nil)
    }
}
