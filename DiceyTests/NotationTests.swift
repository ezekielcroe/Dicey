//
//  NotationTests.swift
//  DiceyTests
//

import Foundation
import Testing
@testable import Dicey

@Suite("Notation")
struct NotationTests {
    @Test(arguments: ["4d6kh3+2", "2d20kl1", "3d8x", "2d10kh1x>=9", "5d10x>=10cs>=8 >= 2",
                      "4dF+1", "2d6rr<=2", "1d8+1d12kh1", "5d6kl2r<=1", "1d20+5 >= 15", "1d100 <= 45",
                      "4d6dl1", "2d6!!>=5", "6d6cs=1 == 2", "3d{0,0,1,2}+1"])
    func roundTrips(_ text: String) throws {
        let parsed = try Notation.parse(text)
        #expect(Notation.format(parsed) == text)
        #expect(try Notation.parse(Notation.format(parsed)) == parsed)
    }

    @Test func everyPresetParses() {
        for preset in Preset.sections.flatMap(\.presets) {
            #expect((try? Notation.parse(preset.notation)) != nil, "\(preset.name)")
        }
    }

    @Test func aliasesAndNormalisation() throws {
        #expect(try Notation.parse("d%") == Notation.parse("1d100"))
        #expect(try Notation.parse("4d6dl1").rules.keepMode == .dropLowest)
        #expect(try Notation.parse("4d6dh1").rules.keepMode == .dropHighest)
        #expect(try Notation.parse("6d6cs=1").success == FaceTest(comparison: .equal, value: 1))
        #expect(try Notation.parse("2d6!!").rules.compounds)
        #expect(try Notation.parse("4d{0,1,1,2}").groups.first?.kind == .custom([0, 1, 1, 2]))
        #expect(try Notation.parse("2d20k1") == Notation.parse("2d20kh1"))
        #expect(try Notation.parse("3d6!") == Notation.parse("3d6x"))
        #expect(try Notation.parse("3d10x>8") == Notation.parse("3d10x>=9"))
        #expect(try Notation.parse("2d6r<3") == Notation.parse("2d6r<=2"))
        #expect(try Notation.parse("1D20 + 5 ≥ 15") == Notation.parse("1d20+5 >= 15"))
        #expect(try Notation.parse("2d6+1d6").groups == [DiceGroup(kind: .standard(6), count: 3)])
        #expect(try Notation.parse("5 + 1d4 - 2").modifier == 3)
    }

    @Test func spaceSeparatesGoalFromExplosionThreshold() throws {
        let attached = try Notation.parse("3d6x>=5")
        #expect(attached.rules.explodeMode == .atLeast && !attached.hasGoal)
        let spaced = try Notation.parse("3d6x >= 5")
        #expect(spaced.rules.explodeMode == .onMax && spaced.hasGoal && spaced.goalTarget == 5)
    }

    @Test(arguments: ["", "  ", "2d", "1d1", "1d1001", "abc", "2d6q", "-1d6", "101d6", "60d6+60d6",
                      "5d10cs", "1d20 >=", "2d6r>=3", "3d6x<=2", "(n)d6", "2d{1}"])
    func rejects(_ text: String) {
        #expect(throws: Notation.ParseError.self) { try Notation.parse(text) }
    }
}

@Suite("Editing a pool")
struct PoolEditingTests {
    @Test func removingDiceDownToEmpty() {
        var groups: [DiceGroup] = []
        groups.add(.standard(6))
        groups.add(.standard(6))
        groups.add(.standard(20))
        groups.removeDie(at: 0)
        #expect(groups == [DiceGroup(kind: .standard(6), count: 1), DiceGroup(kind: .standard(20), count: 1)])
        groups.removeDie(at: 0)    // the last d6 removes its group (this used to recurse forever)
        groups.removeDie(at: 0)
        #expect(groups.isEmpty)
        groups.removeDie(at: 0)    // nothing left: a stale tap is ignored
        #expect(groups.isEmpty)
    }

    @Test func paramSizedGroupsGoInOneStep() {
        var groups = [DiceGroup(kind: .standard(6), count: 1, countParam: "skill")]
        groups.removeDie(at: 0)
        #expect(groups.isEmpty)
    }

    @Test func anEmptyRollIsSafeEverywhere() async {
        let empty = RollConfig()
        #expect(Notation.format(empty) == "")
        #expect(await Engine.distribution(of: empty) == nil)
        #expect(Program(empty.mechanic) != nil)
        #expect(Roller.roll(empty).total == 0)
    }
}

@Suite("Saving")
struct PersistenceTests {
    @Test func configsSaveAsNotation() throws {
        let config = try Notation.parse("5d10x>=10cs>=8 >= 2")
        let data = try JSONEncoder().encode(config)
        #expect(String(decoding: data, as: UTF8.self) == "\"5d10x>=10cs>=8 >= 2\"")
        #expect(try JSONDecoder().decode(RollConfig.self, from: data) == config)
    }

    @Test func unreadableConfigBecomesEmptyInsteadOfFailing() throws {
        let decoded = try JSONDecoder().decode(RollConfig.self, from: Data("\"not dice\"".utf8))
        #expect(decoded.isEmpty)
    }

    @Test @MainActor func stateSurvivesRelaunch() throws {
        let suite = "dicey.tests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let model = AppModel(defaults: defaults)
        #expect(model.systems.map(\.name) == ["Saved rolls", "Examples"])
        model.roll = try Notation.parse("3d6 >= 12")
        model.save(model.roll, named: "Hard check")
        model.systems[1].mechanics[0].text = "hope = 1d12\n# kept as written"
        model.versus.tieRule = .second
        let entry = model.rollDice()

        let reopened = AppModel(defaults: defaults)
        #expect(reopened.roll == model.roll)
        #expect(reopened.systems[0].mechanics.map(\.name) == ["Hard check"])
        #expect(reopened.systems[0].mechanics[0].mechanic == model.roll.mechanic)
        #expect(reopened.systems[1].mechanics[0].text == "hope = 1d12\n# kept as written")
        #expect(reopened.versus.tieRule == .second)
        #expect(reopened.history.first?.id == entry.id)
        #expect(reopened.history.first?.result.total == entry.result.total)
    }

    @Test @MainActor func unreadableDataIsSetAsideNotLost() throws {
        let suite = "dicey.tests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let garbage = Data("not json".utf8)
        defaults.set(garbage, forKey: "dicey.systems")

        let model = AppModel(defaults: defaults)
        #expect(model.systems.map(\.name) == ["Saved rolls", "Examples"])
        model.save(try Notation.parse("1d6"), named: "x")
        #expect(defaults.data(forKey: "dicey.unreadable.systems") == garbage)
    }

    @Test @MainActor func historyIsCapped() throws {
        let suite = "dicey.tests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let model = AppModel(defaults: defaults)
        for _ in 0..<(AppModel.historyLimit + 5) { model.rollDice() }
        #expect(model.history.count == AppModel.historyLimit)
    }
}
