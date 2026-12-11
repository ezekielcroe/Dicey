//
//  LessonTests.swift
//  DiceyTests
//
//  Every lesson is played through with "Show me": no step may be done before
//  the user acts, every step must complete once done, and lessons must leave
//  the user's own roll and matchup as they were.
//

import Foundation
import Testing
@testable import Dicey

@MainActor
private func freshModel() throws -> (AppModel, UserDefaults, String) {
    let suite = "dicey.tests.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    return (AppModel(defaults: defaults), defaults, suite)
}

@MainActor
@Suite("Lessons")
struct LessonTests {
    /// Listed here because test arguments are built off the main actor.
    nonisolated static let ids = ["first-roll", "advantage", "find-target", "success-pools", "exploding",
                                  "head-to-head", "save-compare", "blocks", "outcomes", "odds-grid",
                                  "targets", "battle", "clocks"]

    @Test func everyLessonIsTested() {
        #expect(Lesson.all.map(\.id) == Self.ids)
    }

    @Test(arguments: ids)
    func everyLessonCanBeCompleted(_ id: String) throws {
        let (model, defaults, suite) = try freshModel()
        defer { defaults.removePersistentDomain(forName: suite) }
        let lesson = try #require(Lesson.find(id))
        let ownRoll = try Notation.parse("3d8+1 >= 12")
        model.roll = ownRoll
        model.versus.first.name = "Mine"
        // With the rest done, finishing this lesson ends its track.
        model.completedLessons = Set(Self.ids).subtracting([id])

        model.startLesson(lesson)
        for (i, step) in lesson.steps.enumerated() {
            let active = try #require(model.lesson)
            #expect(active.step == i)
            if let isDone = step.isDone {
                #expect(!isDone(model, active), "\(id) step \(i + 1) is done before the user acts")
                let showMe = try #require(step.showMe, "\(id) step \(i + 1) waits but has no Show me")
                showMe(model, active)
                #expect(isDone(model, active), "\(id) step \(i + 1): Show me doesn't complete it")
            }
            model.advanceLesson()
        }

        #expect(model.lesson == nil)
        #expect(model.completedLessons.contains(id))
        #expect(model.finishedTrack == lesson.track)
        #expect(model.roll == ownRoll)
        #expect(model.versus.first.name == "Mine")
    }

    /// Plays the current lesson to its end with Show me and Next.
    private func playThrough(_ model: AppModel) {
        guard let id = model.lesson?.id else { return }
        while let active = model.lesson, active.id == id {
            if let step = model.currentStep, step.isDone?(model, active) == false { step.showMe?(model, active) }
            model.advanceLesson()
        }
    }

    @Test(arguments: Lesson.Track.allCases.map(\.rawValue))
    func aTrackRunsStraightThrough(_ name: String) throws {
        let (model, defaults, suite) = try freshModel()
        defer { defaults.removePersistentDomain(forName: suite) }
        let track = try #require(Lesson.Track(rawValue: name))
        let ownRoll = model.roll
        model.startTrack(track)

        var visited: [String] = []
        while let id = model.lesson?.id {
            visited.append(id)
            playThrough(model)
        }
        #expect(visited == track.lessons.map(\.id))
        #expect(model.finishedTrack == track && !model.showsTips)
        #expect(model.roll == ownRoll)
        #expect(model.trackToTry(after: track) != track)
    }

    @Test func skippingAndEnding() throws {
        let (model, defaults, suite) = try freshModel()
        defer { defaults.removePersistentDomain(forName: suite) }
        let ownRoll = model.roll
        model.startTrack(.roll)
        model.skipLesson()
        #expect(model.lesson?.id == "advantage" && model.completedLessons.isEmpty)
        model.endTutorial(hidingTips: true)
        #expect(model.lesson == nil && model.finishedTrack == nil)
        #expect(model.roll == ownRoll && !model.showsTips)
        #expect(AppModel(defaults: defaults).tipsHidden)
    }

    @Test func skippingTheLastLessonJustStops() throws {
        let (model, defaults, suite) = try freshModel()
        defer { defaults.removePersistentDomain(forName: suite) }
        model.startLesson(try #require(Lesson.find("find-target")))
        model.skipLesson()
        #expect(model.lesson == nil && model.finishedTrack == nil && model.showsTips)
    }

    @Test func quittingRestoresWithoutMarkingDone() throws {
        let (model, defaults, suite) = try freshModel()
        defer { defaults.removePersistentDomain(forName: suite) }
        let ownRoll = model.roll
        model.startLesson(try #require(Lesson.find("first-roll")))
        #expect(model.roll.isEmpty)
        model.endLesson(completed: false)
        #expect(model.roll == ownRoll && model.completedLessons.isEmpty && model.lesson == nil)
    }

    @Test func aLessonSurvivesRelaunch() throws {
        let (model, defaults, suite) = try freshModel()
        defer { defaults.removePersistentDomain(forName: suite) }
        let ownRoll = model.roll
        model.startLesson(try #require(Lesson.find("advantage")))
        model.advanceLesson()

        let reopened = AppModel(defaults: defaults)
        #expect(reopened.lesson?.id == "advantage" && reopened.lesson?.step == 1)
        #expect(reopened.hasSeenWelcome)
        reopened.endLesson(completed: false)
        #expect(reopened.roll == ownRoll)
    }

    @Test func aDesignLessonReopensOnItsMechanic() throws {
        let (model, defaults, suite) = try freshModel()
        defer { defaults.removePersistentDomain(forName: suite) }
        model.startLesson(try #require(Lesson.find("targets")))
        let mechanic = model.lesson?.mechanicID

        let reopened = AppModel(defaults: defaults)
        #expect(reopened.tab == .design)
        #expect(reopened.selection == mechanic && mechanic != nil)
    }

    @Test func aLessonFromAnOlderVersionIsCleanedUp() throws {
        let (model, defaults, suite) = try freshModel()
        defer { defaults.removePersistentDomain(forName: suite) }
        let ownRoll = model.roll
        model.lesson = ActiveLesson(id: "retired-lesson", stashedRoll: ownRoll, stashedVersus: model.versus)
        model.roll = RollConfig()

        let reopened = AppModel(defaults: defaults)
        #expect(reopened.lesson == nil)
        #expect(reopened.roll == ownRoll)
    }

    @Test func designLessonsAddMechanicsWithoutReplacingAny() throws {
        let (model, defaults, suite) = try freshModel()
        defer { defaults.removePersistentDomain(forName: suite) }
        let before = model.systems.flatMap(\.mechanics).map(\.text)
        model.startLesson(try #require(Lesson.find("blocks")))
        let after = model.systems.flatMap(\.mechanics).map(\.text)
        #expect(Array(after.prefix(before.count)) == before)
        #expect(model.systems.last?.name == "Tutorial")
        #expect(model.tab == .design && model.selection == model.lesson?.mechanicID)
    }

    @Test func nextLessonFollowsTrackOrder() {
        let model = AppModel(defaults: UserDefaults(suiteName: "dicey.tests.order")!)
        #expect(model.lesson(after: "first-roll")?.id == "advantage")
        #expect(model.lesson(after: "find-target") == nil)
        model.completedLessons = ["advantage"]
        #expect(model.lesson(after: "first-roll")?.id == "find-target")
        #expect(model.trackToTry(after: .design) == .roll)
    }

    /// The figures quoted in lesson text, checked against the engine.
    @Test func numbersInTheLessonsAreRight() throws {
        func chance(_ notation: String) throws -> Double {
            let r = try #require(Engine.calculate(try Notation.parse(notation).mechanic))
            return r.outcomeChances[0]
        }
        #expect(abs(try chance("1d20+5 >= 15") - 0.55) < 1e-9)
        #expect(abs(try chance("2d20kh1+5 >= 15") - 0.7975) < 1e-9)
        #expect(abs(try chance("1d20+7 >= 15") - 0.65) < 1e-9)
        #expect(try chance("6d10cs>=8 >= 2").percent == "58.0%")
        #expect(try chance("1d6 >= 7") == 0)
        #expect(abs(try chance("1d6x >= 7") - 1.0 / 6) < 1e-9)

        let vs = Contest(Engine.calculate(try Notation.parse("1d20+5").mechanic)!.result,
                         Engine.calculate(try Notation.parse("1d20+3").mechanic)!.result)
        #expect(vs.tie.percent == "4.5%")

        // 2d6 moves with stat 1: hits 72.2%, and 58.3% once a weak hit needs 8.
        var moves = try Notation.parseMechanic(Template.all.first { $0.name == "2d6 moves" }!.text)
        func hits(_ m: Mechanic) -> Double { Metric.defaultFocus(m).value(Engine.calculate(m)!, m) }
        #expect(hits(moves).percent == "72.2%")
        moves.outcomes[1].condition = .compare(.name("result"), .atLeast, .number(8))
        #expect(hits(moves).percent == "58.3%")

        // A critical on 12 with 2d6.
        let crit = try Notation.parseMechanic("roll = 2d6\nresult = roll\nCritical: result >= 12\nOther: otherwise")
        #expect(Engine.calculate(crit)!.outcomeChances[0].percent == "2.8%")

        // The default battle: the Ogre wins 95%.
        #expect(BattleMath.calculate(Battle())!.secondWins.percent == "95.0%")
    }
}
