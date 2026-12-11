//
//  Lessons.swift
//  Dicey
//
//  The built-in tutorial: short, hands-on lessons that run inside the real app.
//  A lesson sets up an example, then each step points at a control and waits
//  until the app's state shows the step was done. Nothing the user built is
//  overwritten: their roll and Versus matchup are put back when a lesson ends,
//  and design lessons add new mechanics to a "Tutorial" system.
//

import Foundation

/// Controls a lesson can point at. Views opt in with `.coachMark(_:)`.
enum CoachMark: String, Codable, Hashable {
    case notationField, diceTray, keepRow, explodeRow, readAsRow, goalRow, rollButton, chart, targetFinder
    case versusResults, tieRule, versusEditors, battleResults, battleSides
    case buildPicker, poolsLayer, outcomesLayer, sliders, outcomeStrip, designTools, targetsTool, raceClocks

    /// Marks that live in the Design workbench's analysis pane rather than the builder.
    var isInAnalysis: Bool { [.sliders, .outcomeStrip, .designTools, .targetsTool, .raceClocks].contains(self) }
}

struct LessonStep {
    let text: String
    var mark: CoachMark? = nil
    /// When set, the step completes by itself once this returns true.
    /// When nil, the user taps Next.
    var isDone: ((AppModel, ActiveLesson) -> Bool)? = nil
    /// "Show me": does the step for the user.
    var showMe: ((AppModel, ActiveLesson) -> Void)? = nil
}

struct Lesson: Identifiable {
    let id: String
    let track: Track
    let title: String
    let summary: String
    var setup: (AppModel, inout ActiveLesson) -> Void
    let steps: [LessonStep]

    enum Track: String, CaseIterable, Identifiable {
        case roll = "Just roll"
        case odds = "Check a system’s odds"
        case design = "Design my own"
        var id: String { rawValue }

        var blurb: String {
            switch self {
            case .roll: "Roll dice, set a goal, and see your chances. For players and GMs."
            case .odds: "Success pools, exploding dice, and rolls head to head."
            case .design: "Build your own resolution mechanics and tune them."
            }
        }

        var symbol: String {
            switch self {
            case .roll: "dice"
            case .odds: "chart.bar.xaxis"
            case .design: "pencil.and.ruler"
            }
        }

        var lessons: [Lesson] { Lesson.all.filter { $0.track == self } }
    }

    static func find(_ id: String) -> Lesson? { all.first { $0.id == id } }
}

/// A lesson in progress. Saved, so a lesson survives the app being closed.
nonisolated struct ActiveLesson: Codable, Sendable {
    let id: String
    var step = 0
    /// The mechanic a design lesson created.
    var mechanicID: UUID? = nil
    /// The tab the lesson runs on, so it reopens there after a relaunch.
    var tab: AppTab? = nil
    /// Counts taken when the step began, for steps like "roll once more".
    var baseline = Baseline()
    /// What the lesson replaces, put back when it ends.
    let stashedRoll: RollConfig
    let stashedVersus: Versus

    struct Baseline: Codable, Sendable {
        var history = 0
        var savedRolls = 0
        var encounters = 0
        var targets = 0
    }
}

// MARK: - Running lessons

extension AppModel {
    var currentLesson: Lesson? { lesson.flatMap { Lesson.find($0.id) } }

    var currentStep: LessonStep? {
        guard let lesson, let steps = currentLesson?.steps, steps.indices.contains(lesson.step) else { return nil }
        return steps[lesson.step]
    }

    var currentMark: CoachMark? { currentStep?.mark }

    func startLesson(_ definition: Lesson) {
        if lesson != nil { endLesson(completed: false) }
        var active = ActiveLesson(id: definition.id, stashedRoll: roll, stashedVersus: versus)
        definition.setup(self, &active)
        active.tab = tab
        active.baseline = baseline(active)
        lesson = active
        hasSeenWelcome = true
        finishedTrack = nil
    }

    /// Moves to the next step. After the last step, the lesson is done and
    /// the track carries on with its next unfinished lesson.
    func advanceLesson() {
        guard var active = lesson, let steps = currentLesson?.steps else { return }
        if active.step + 1 >= steps.count { return moveOn(from: active.id, completed: true) }
        active.step += 1
        active.baseline = baseline(active)
        lesson = active
    }

    func stepBack() {
        guard var active = lesson, active.step > 0 else { return }
        active.step -= 1
        active.baseline = baseline(active)
        lesson = active
    }

    /// Ends the lesson and puts back the roll and matchup it replaced.
    func endLesson(completed: Bool) {
        guard let active = lesson else { return }
        if completed { completedLessons.insert(active.id) }
        roll = active.stashedRoll
        versus = active.stashedVersus
        lesson = nil
    }

    /// Skips the rest of this lesson and starts the next one in its track.
    func skipLesson() {
        guard let active = lesson else { return }
        moveOn(from: active.id, completed: false)
    }

    /// Stops the lesson and the track. Optionally turns off the tab tips too.
    func endTutorial(hidingTips: Bool = false) {
        endLesson(completed: false)
        finishedTrack = nil
        if hidingTips { tipsHidden = true }
    }

    private func moveOn(from id: String, completed: Bool) {
        endLesson(completed: completed)
        if let next = lesson(after: id) {
            startLesson(next)
        } else if completed {
            finishedTrack = Lesson.find(id)?.track
        }
    }

    /// The next lesson in the same track that isn't done yet.
    func lesson(after id: String) -> Lesson? {
        guard let done = Lesson.find(id), let i = done.track.lessons.firstIndex(where: { $0.id == id }) else { return nil }
        return done.track.lessons.dropFirst(i + 1).first { !completedLessons.contains($0.id) }
    }

    /// Where the current lesson sits in its track, counting from 1.
    var trackPosition: (index: Int, count: Int)? {
        guard let lesson = currentLesson, let i = lesson.track.lessons.firstIndex(where: { $0.id == lesson.id }) else { return nil }
        return (i + 1, lesson.track.lessons.count)
    }

    /// The first track with a lesson left to do, offered when one finishes.
    func trackToTry(after track: Lesson.Track) -> Lesson.Track? {
        let order = Lesson.Track.allCases
        let rest = order.drop { $0 != track }.dropFirst() + order.prefix { $0 != track }
        return rest.first { $0.lessons.contains { !completedLessons.contains($0.id) } }
    }

    func startTrack(_ track: Lesson.Track) {
        if let first = track.lessons.first(where: { !completedLessons.contains($0.id) }) ?? track.lessons.first {
            startLesson(first)
        }
    }

    var savedRollCount: Int { systems.first { $0.id == Self.savedRollsID }?.mechanics.count ?? 0 }

    func baseline(_ active: ActiveLesson) -> ActiveLesson.Baseline {
        .init(history: history.count, savedRolls: savedRollCount, encounters: encounters.count,
              targets: tutorialSaved(active)?.targets.count ?? 0)
    }

    // MARK: Design lessons

    /// Adds a mechanic to the "Tutorial" system and opens it in Design.
    func addTutorialMechanic(named name: String, text: String) -> UUID {
        let systemID: UUID
        if let existing = systems.first(where: { $0.name == "Tutorial" }) {
            systemID = existing.id
        } else {
            let system = DesignSystem(name: "Tutorial", notes: "Mechanics made in the lessons. Keep, edit or delete them.")
            systems.append(system)
            systemID = system.id
        }
        let mechanic = SavedMechanic(name: name, text: text)
        add(mechanic, to: systemID)
        selection = mechanic.id
        tab = .design
        // Lessons point at blocks, so start there.
        UserDefaults.standard.set(BuildMode.blocks.rawValue, forKey: "design.buildMode")
        return mechanic.id
    }

    func tutorialSaved(_ active: ActiveLesson) -> SavedMechanic? {
        mechanicIndex(active.mechanicID).map { systems[$0.system].mechanics[$0.mechanic] }
    }

    func tutorialMechanic(_ active: ActiveLesson) -> Mechanic? { tutorialSaved(active)?.mechanic }

    func editTutorialMechanic(_ active: ActiveLesson, _ change: (inout SavedMechanic, inout Mechanic) -> Void) {
        guard let i = mechanicIndex(active.mechanicID) else { return }
        var saved = systems[i.system].mechanics[i.mechanic]
        guard var m = saved.mechanic else { return }
        change(&saved, &m)
        saved.text = Notation.format(m)
        systems[i.system].mechanics[i.mechanic] = saved
    }
}

enum BuildMode: String { case blocks, text }

// MARK: - The lessons

private func roll(_ notation: String) -> RollConfig { (try? Notation.parse(notation)) ?? RollConfig() }
private func template(_ name: String) -> String { Template.all.first { $0.name == name }?.text ?? "" }
private func count(_ kind: DieKind, in groups: [DiceGroup]) -> Int {
    groups.filter { $0.kind == kind }.reduce(0) { $0 + $1.count }
}
private func atLeast(_ reading: String, _ n: Int) -> Condition { .compare(.name(reading), .atLeast, .number(n)) }

private let twoDiceMechanic = """
    roll = 2d6

    result = roll

    Success: result >= 8
    Failure: otherwise
    """

extension Lesson {
    static let all: [Lesson] = [
        // MARK: Just roll
        Lesson(id: "first-roll", track: .roll, title: "Your first roll",
               summary: "Type a roll, set a goal, and roll it.",
               setup: { m, _ in m.roll = RollConfig(); m.tab = .roll }, steps: [
            LessonStep(text: "Type 1d20+5 in the box at the top, then tap Done. That's one twenty-sided die plus 5.",
                       mark: .notationField,
                       isDone: { m, _ in count(.standard(20), in: m.roll.groups) == 1 && m.roll.modifier == 5 },
                       showMe: { m, _ in m.roll = roll("1d20+5") }),
            LessonStep(text: "Set a goal: in Goal under Rules, choose At least, then step the number up to 15.",
                       mark: .goalRow,
                       isDone: { m, _ in m.roll.hasGoal && m.roll.goalComparison == .atLeast && m.roll.goalTarget == 15 },
                       showMe: { m, _ in m.roll.hasGoal = true; m.roll.goalComparison = .atLeast; m.roll.goalTarget = 15 }),
            LessonStep(text: "The big number is your chance of success: 55%. Now tap Roll.",
                       mark: .rollButton,
                       isDone: { m, a in m.history.count > a.baseline.history },
                       showMe: { m, _ in m.rollDice() }),
            LessonStep(text: "Each roll is kept in the History tab, where you can tap it to open it again. That's the basics!"),
        ]),
        Lesson(id: "advantage", track: .roll, title: "Advantage or a bonus?",
               summary: "Keep the higher of two d20s, and compare it with a flat bonus.",
               setup: { m, _ in m.roll = roll("1d20+5 >= 15"); m.tab = .roll }, steps: [
            LessonStep(text: "This roll succeeds 55% of the time. For advantage, tap the d20 in the tray to add a second one.",
                       mark: .diceTray,
                       isDone: { m, _ in count(.standard(20), in: m.roll.groups) == 2 },
                       showMe: { m, _ in m.roll.groups.add(.standard(20)) }),
            LessonStep(text: "Now keep only the better die: under Keep, choose Highest, keeping 1.",
                       mark: .keepRow,
                       isDone: { m, _ in m.roll.rules.keepMode == .highest && m.roll.rules.keepCount == 1 },
                       showMe: { m, _ in m.roll.rules.keepMode = .highest; m.roll.rules.keepCount = 1 }),
            LessonStep(text: "Advantage makes it 79.8%. Compare a flat +2 instead: type 1d20+7 >= 15 in the box.",
                       mark: .notationField,
                       isDone: { m, _ in m.roll == roll("1d20+7 >= 15") },
                       showMe: { m, _ in m.roll = roll("1d20+7 >= 15") }),
            LessonStep(text: "That's 65%. Here advantage is worth about +5. It helps most when you need around 10 on the die."),
        ]),
        Lesson(id: "find-target", track: .roll, title: "Find the right difficulty",
               summary: "Ask what target gives a chance you want.",
               setup: { m, _ in m.roll = roll("1d20+5"); m.tab = .roll }, steps: [
            LessonStep(text: "Scroll to Find a target and drag the slider to the chance you'd like, say 70%.",
                       mark: .targetFinder),
            LessonStep(text: "Tap Use to make that target the goal.",
                       mark: .targetFinder,
                       isDone: { m, _ in m.roll.hasGoal },
                       showMe: { m, _ in
                           let d = Engine.calculate(m.roll.mechanic)?.result
                           m.roll.hasGoal = true
                           m.roll.goalComparison = .atLeast
                           m.roll.goalTarget = d?.target(for: 0.7, .atLeast).target ?? 13
                       }),
            LessonStep(text: "The chart now shades the results that succeed. Drag across it to read the chance of any result.",
                       mark: .chart),
        ]),

        // MARK: Check a system's odds
        Lesson(id: "success-pools", track: .odds, title: "Success pools",
               summary: "Count the dice that hit, instead of adding them up.",
               setup: { m, _ in m.roll = roll("6d10"); m.tab = .roll }, steps: [
            LessonStep(text: "Some games count dice instead of adding them. Under Read as, choose Count dice.",
                       mark: .readAsRow,
                       isDone: { m, _ in m.roll.countsSuccesses },
                       showMe: { m, _ in m.roll.countsSuccesses = true }),
            LessonStep(text: "Count dice showing 8 or more: keep At least and step the number up to 8.",
                       mark: .readAsRow,
                       isDone: { m, _ in m.roll.countsSuccesses && m.roll.success == FaceTest(comparison: .atLeast, value: 8) },
                       showMe: { m, _ in m.roll.countsSuccesses = true; m.roll.success = FaceTest(comparison: .atLeast, value: 8) }),
            LessonStep(text: "Now ask for at least 2 successes: set Goal to At least 2.",
                       mark: .goalRow,
                       isDone: { m, _ in m.roll.hasGoal && m.roll.goalComparison == .atLeast && m.roll.goalTarget == 2 },
                       showMe: { m, _ in m.roll.hasGoal = true; m.roll.goalComparison = .atLeast; m.roll.goalTarget = 2 }),
            LessonStep(text: "Six dice get 2 successes 58% of the time. Add dice with the tray and watch the chance climb."),
        ]),
        Lesson(id: "exploding", track: .odds, title: "Exploding dice",
               summary: "Let the top face roll again and add.",
               setup: { m, _ in m.roll = roll("1d6 >= 7"); m.tab = .roll }, steps: [
            LessonStep(text: "A d6 can never reach 7, so the chance is 0%. Under Explode, choose On max.",
                       mark: .explodeRow,
                       isDone: { m, _ in m.roll.rules.explodeMode == .onMax },
                       showMe: { m, _ in m.roll.rules.explodeMode = .onMax }),
            LessonStep(text: "Now a 6 rolls again and adds, so 7 or more comes up 1 time in 6. Try On or above to explode on lower faces too.",
                       mark: .explodeRow),
        ]),
        Lesson(id: "head-to-head", track: .odds, title: "Head to head",
               summary: "Two rolls against each other: who wins, and by how much.",
               setup: { m, _ in
                   let battle = m.versus.battle
                   m.versus = Versus()
                   m.versus.battle = battle
                   m.tab = .versus
               }, steps: [
            LessonStep(text: "Versus pits two rolls against each other. Hero rolls 1d20+5 and Foe rolls 1d20+3.",
                       mark: .versusResults),
            LessonStep(text: "They tie 4.5% of the time. Decide who wins ties: choose First side wins ties.",
                       mark: .tieRule,
                       isDone: { m, _ in m.versus.tieRule == .first },
                       showMe: { m, _ in m.versus.tieRule = .first }),
            LessonStep(text: "Give Foe the edge: in Foe's rules, raise the Modifier to +6. On a narrow screen, tap Edit Foe first.",
                       mark: .versusEditors,
                       isDone: { m, _ in m.versus.second.config.modifier == 6 },
                       showMe: { m, _ in m.versus.second.config.modifier = 6 }),
            LessonStep(text: "Now Foe is favoured. For a whole fight rather than one roll, switch to Battle."),
        ]),
        Lesson(id: "save-compare", track: .odds, title: "Save and compare",
               summary: "Keep rolls and overlay them on one chart.",
               setup: { m, _ in m.roll = roll("2d6"); m.tab = .roll }, steps: [
            LessonStep(text: "Tap the bookmark at the top of the screen, then Save.",
                       isDone: { m, a in m.savedRollCount > a.baseline.savedRolls },
                       showMe: { m, _ in m.save(m.roll, named: Notation.format(m.roll)) }),
            LessonStep(text: "Type 3d4 in the box and save that too.",
                       mark: .notationField,
                       isDone: { m, a in m.savedRollCount > a.baseline.savedRolls },
                       showMe: { m, _ in m.roll = roll("3d4"); m.save(m.roll, named: "3d4") }),
            LessonStep(text: "Saved rolls live in the Design tab, under Saved rolls. Open one and choose Compare to overlay them."),
        ]),

        // MARK: Design my own
        Lesson(id: "blocks", track: .design, title: "Blocks and text",
               summary: "How a mechanic is built, and two ways to edit it.",
               setup: { m, a in a.mechanicID = m.addTutorialMechanic(named: "My first mechanic", text: twoDiceMechanic) }, steps: [
            LessonStep(text: "A mechanic is built in layers: dice pools (cyan), readings (amber) and outcomes (green). This one rolls 2d6 and succeeds on 8 or more.",
                       mark: .poolsLayer),
            LessonStep(text: "In the roll pool, tap the d6 in its tray to add a third die.",
                       mark: .poolsLayer,
                       isDone: { m, a in m.tutorialMechanic(a).map { count(.standard(6), in: $0.pools[0].groups) == 3 } ?? false },
                       showMe: { m, a in m.editTutorialMechanic(a) { _, mech in mech.pools[0].groups.add(.standard(6)) } }),
            LessonStep(text: "Raise the bar: in the Success outcome, step 8 up to 10.",
                       mark: .outcomesLayer,
                       isDone: { m, a in m.tutorialMechanic(a)?.outcomes.first?.condition == atLeast("result", 10) },
                       showMe: { m, a in m.editTutorialMechanic(a) { _, mech in mech.outcomes[0].condition = atLeast("result", 10) } }),
            LessonStep(text: "Now tap Text at the top. It's the same mechanic written out, and editing either view updates the other.",
                       mark: .buildPicker),
        ]),
        Lesson(id: "outcomes", track: .design, title: "Name your outcomes",
               summary: "Add a critical result and put it first.",
               setup: { m, a in a.mechanicID = m.addTutorialMechanic(named: "Criticals", text: twoDiceMechanic) }, steps: [
            LessonStep(text: "Tap the + beside Outcomes to add an outcome.",
                       mark: .outcomesLayer,
                       isDone: { m, a in (m.tutorialMechanic(a)?.outcomes.count ?? 0) >= 3 },
                       showMe: { m, a in m.editTutorialMechanic(a) { _, mech in
                           mech.outcomes.insert(.init(name: "Outcome 1", condition: atLeast("result", 10)), at: 1)
                       } }),
            LessonStep(text: "Tap the new outcome's name and rename it Critical.",
                       mark: .outcomesLayer,
                       isDone: { m, a in m.tutorialMechanic(a)?.outcomes.contains { $0.name == "Critical" } ?? false },
                       showMe: { m, a in m.editTutorialMechanic(a) { _, mech in
                           if let i = mech.outcomes.firstIndex(where: { $0.name.hasPrefix("Outcome") }) { mech.outcomes[i].name = "Critical" }
                       } }),
            LessonStep(text: "Outcomes are checked from the top, and the first match wins. Move Critical up to the top with its arrow.",
                       mark: .outcomesLayer,
                       isDone: { m, a in m.tutorialMechanic(a)?.outcomes.first?.name == "Critical" },
                       showMe: { m, a in m.editTutorialMechanic(a) { _, mech in
                           if let i = mech.outcomes.firstIndex(where: { $0.name == "Critical" }) {
                               mech.outcomes.insert(mech.outcomes.remove(at: i), at: 0)
                           }
                       } }),
            LessonStep(text: "Make Critical happen on a 12: step its number up to 12.",
                       mark: .outcomesLayer,
                       isDone: { m, a in m.tutorialMechanic(a)?.outcomes.first { $0.name == "Critical" }?.condition == atLeast("result", 12) },
                       showMe: { m, a in m.editTutorialMechanic(a) { _, mech in
                           if let i = mech.outcomes.firstIndex(where: { $0.name == "Critical" }) { mech.outcomes[i].condition = atLeast("result", 12) }
                       } }),
            LessonStep(text: "The strip shows how often each outcome happens. A 12 on 2d6 comes up 2.8% of the time.",
                       mark: .outcomeStrip),
        ]),
        Lesson(id: "odds-grid", track: .design, title: "Params and the odds grid",
               summary: "See how the odds move as numbers change.",
               setup: { m, a in a.mechanicID = m.addTutorialMechanic(named: "Attack grid", text: template("d20 attack")) }, steps: [
            LessonStep(text: "Params are numbers you can vary, like a bonus or armour class. Drag the bonus slider and watch the chances change.",
                       mark: .sliders),
            LessonStep(text: "In Design tools, the odds grid shows the chance to hit for every bonus (rows) against every armour class (columns).",
                       mark: .designTools),
            LessonStep(text: "Measuring sets what's counted; it starts with every kind of success. Solve finds the param value for a chance you want.",
                       mark: .designTools),
        ]),
        Lesson(id: "targets", track: .design, title: "Design targets",
               summary: "Say what a mechanic should do, and let Dicey check it.",
               setup: { m, a in a.mechanicID = m.addTutorialMechanic(named: "Move targets", text: template("2d6 moves")) }, steps: [
            LessonStep(text: "In Targets, tap Add a target for what's measured: here, any kind of hit.",
                       mark: .targetsTool,
                       isDone: { m, a in (m.tutorialSaved(a)?.targets.count ?? 0) > a.baseline.targets },
                       showMe: { m, a in m.editTutorialMechanic(a) { saved, mech in
                           saved.targets.append(DesignTarget(outcomes: ["Strong hit", "Weak hit"], low: 0.65, high: 0.75,
                                                             params: mech.paramValues()))
                       } }),
            LessonStep(text: "Say hits should land 55% to 65% of the time: set the target's bounds.",
                       mark: .targetsTool,
                       isDone: { m, a in m.tutorialSaved(a)?.targets.last.map { abs($0.low - 0.55) < 0.001 && abs($0.high - 0.65) < 0.001 } ?? false },
                       showMe: { m, a in m.editTutorialMechanic(a) { saved, _ in
                           if !saved.targets.isEmpty { saved.targets[saved.targets.count - 1].low = 0.55; saved.targets[saved.targets.count - 1].high = 0.65 }
                       } }),
            LessonStep(text: "It fails: hits land 72% of the time. Make them harder: in the Weak hit outcome, step 7 up to 8.",
                       mark: .outcomesLayer,
                       isDone: { m, a in m.tutorialMechanic(a)?.outcomes.first { $0.name == "Weak hit" }?.condition == atLeast("result", 8) },
                       showMe: { m, a in m.editTutorialMechanic(a) { _, mech in
                           if let i = mech.outcomes.firstIndex(where: { $0.name == "Weak hit" }) { mech.outcomes[i].condition = atLeast("result", 8) }
                       } }),
            LessonStep(text: "58%: the target passes. Targets re-check every time you edit, so you know when a change breaks the balance.",
                       mark: .targetsTool),
        ]),
        Lesson(id: "battle", track: .design, title: "Balance a fight",
               summary: "Play out a whole encounter, then save it.",
               setup: { m, _ in m.versus.mode = .battle; m.versus.battle = Battle(); m.tab = .versus }, steps: [
            LessonStep(text: "Battle mode trades blows until one side drops. As set up, the Ogre wins 95% of fights.",
                       mark: .battleResults),
            LessonStep(text: "Even it up: give the Hero 2 attacks a round.",
                       mark: .battleSides,
                       isDone: { m, _ in m.versus.battle.first.attacks == 2 },
                       showMe: { m, _ in m.versus.battle.first.attacks = 2 }),
            LessonStep(text: "Keep this fight: open Encounters and choose Save encounter.",
                       mark: .battleResults,
                       isDone: { m, a in m.encounters.count > a.baseline.encounters },
                       showMe: { m, _ in m.save(m.versus.battle, named: "Tutorial fight") }),
            LessonStep(text: "Saved fights stay in the Encounters menu, and Share sends the result with its setup."),
        ]),
        Lesson(id: "clocks", track: .design, title: "Skill challenges with clocks",
               summary: "Roll until a progress clock or a danger clock fills.",
               setup: { m, a in a.mechanicID = m.addTutorialMechanic(named: "Skill challenge", text: template("2d6 moves")) }, steps: [
            LessonStep(text: "Over time looks past a single roll. Here, rolls race to fill 6 progress before 4 danger.",
                       mark: .raceClocks),
            LessonStep(text: "Make it tenser: lower the danger clock to 3.",
                       mark: .raceClocks,
                       isDone: { m, a in m.tutorialSaved(a)?.race?.danger == 3 },
                       showMe: { m, a in m.editTutorialMechanic(a) { saved, mech in
                           var race = saved.race ?? .starting(for: mech)
                           race.danger = 3
                           saved.race = race
                       } }),
            LessonStep(text: "Clocks suit skill challenges, chases and heists. Set how many segments each outcome ticks to match your rules.",
                       mark: .raceClocks),
        ]),
    ]
}
