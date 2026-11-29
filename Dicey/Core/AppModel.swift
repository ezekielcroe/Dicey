//
//  AppModel.swift
//  Dicey
//
//  App-wide state: the roll being built, the versus matchup, design systems and
//  history. Each is saved to UserDefaults under its own key as it changes, so
//  the app reopens where it was left and one unreadable value can't wipe the rest.
//

import SwiftUI

/// A designer's project: a named collection of mechanics.
nonisolated struct DesignSystem: Identifiable, Codable, Sendable {
    var id = UUID()
    var name: String
    var notes = ""
    var mechanics: [SavedMechanic] = []
}

nonisolated struct SavedMechanic: Identifiable, Codable, Sendable {
    var id = UUID()
    var name: String
    /// Kept exactly as written, so comments in the text view survive.
    var text: String
    /// The mechanic this one was branched from.
    var variantOf: UUID? = nil
    var targets: [DesignTarget] = []
    var isCompared = false
    /// The progress race set up for this mechanic in the design tools.
    var race: RaceSetup? = nil

    var mechanic: Mechanic? { try? Notation.parseMechanic(text) }
}

/// Fields added in later versions decode as their defaults, so older saved
/// mechanics keep loading.
nonisolated extension SavedMechanic {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        text = try c.decode(String.self, forKey: .text)
        variantOf = try c.decodeIfPresent(UUID.self, forKey: .variantOf)
        targets = try c.decodeIfPresent([DesignTarget].self, forKey: .targets) ?? []
        isCompared = try c.decodeIfPresent(Bool.self, forKey: .isCompared) ?? false
        race = try c.decodeIfPresent(RaceSetup.self, forKey: .race)
    }
}

/// A check the designer wants a mechanic to pass, e.g. "Success is 60–70%
/// when skill = 3 and dc = 12".
nonisolated struct DesignTarget: Identifiable, Codable, Sendable, Hashable {
    var id = UUID()
    /// Outcomes counted together, e.g. both kinds of success.
    var outcomes: [String]
    var low: Double
    var high: Double
    var params: [String: Int] = [:]

    /// Compares directly: `low...high` would crash if the bounds ever crossed.
    func accepts(_ value: Double) -> Bool { value >= low && value <= high }
}

nonisolated struct HistoryEntry: Identifiable, Codable, Sendable {
    var id = UUID()
    var date = Date()
    let config: RollConfig
    let result: RollResult
    var isSuccess: Bool? { config.isSuccess(result.total) }
}

nonisolated struct Versus: Codable, Sendable {
    var mode = Mode.contest
    var first = Side(name: "Hero", config: (try? Notation.parse("1d20+5")) ?? RollConfig())
    var second = Side(name: "Foe", config: (try? Notation.parse("1d20+3")) ?? RollConfig())
    var tieRule = TieRule.draw
    var battle = Battle()

    enum Mode: String, CaseIterable, Codable, Sendable { case contest = "One roll each", battle = "Battle" }

    init() {}

    /// Fields added in later versions decode as their defaults.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = Versus()
        mode = try c.decodeIfPresent(Mode.self, forKey: .mode) ?? defaults.mode
        first = try c.decodeIfPresent(Side.self, forKey: .first) ?? defaults.first
        second = try c.decodeIfPresent(Side.self, forKey: .second) ?? defaults.second
        tieRule = try c.decodeIfPresent(TieRule.self, forKey: .tieRule) ?? defaults.tieRule
        battle = try c.decodeIfPresent(Battle.self, forKey: .battle) ?? defaults.battle
    }

    struct Side: Codable, Sendable {
        var name: String
        var config: RollConfig
        var displayName: String {
            let trimmed = name.trimmingCharacters(in: .whitespaces)
            return trimmed.isEmpty ? "Unnamed" : trimmed
        }
    }
}

/// A battle kept for reference, under a name the designer chose.
nonisolated struct SavedEncounter: Identifiable, Codable, Sendable {
    var id = UUID()
    var name: String
    var date = Date()
    var battle: Battle
}

nonisolated enum AppTab: String, Hashable, Codable, Sendable {
    case roll, versus, design, history
}

@Observable
final class AppModel {
    var tab = AppTab.roll

    var roll: RollConfig { didSet { store(roll, "roll") } }
    var versus: Versus { didSet { store(versus, "versus") } }
    var systems: [DesignSystem] { didSet { store(systems, "systems") } }
    var history: [HistoryEntry] { didSet { store(history, "history") } }
    var encounters: [SavedEncounter] { didSet { store(encounters, "encounters") } }

    // Tutorial
    var lesson: ActiveLesson? {
        didSet {
            if let lesson { store(lesson, "lesson") } else { defaults.removeObject(forKey: Self.prefix + "lesson") }
        }
    }
    var completedLessons: Set<String> { didSet { store(completedLessons, "completedLessons") } }
    var hasSeenWelcome: Bool { didSet { store(hasSeenWelcome, "hasSeenWelcome") } }
    /// Turns off the one-time tips on each tab.
    var tipsHidden: Bool { didSet { store(tipsHidden, "tipsHidden") } }
    var showingLearn = false
    /// A track whose last lesson was just finished, for the "track done" card.
    var finishedTrack: Lesson.Track?

    static let historyLimit = 200

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        func load<T: Decodable>(_ key: String) -> T? {
            guard let data = defaults.data(forKey: Self.prefix + key) else { return nil }
            if let value = try? JSONDecoder().decode(T.self, from: data) { return value }
            // Unreadable data would be overwritten by the next save, so set it
            // aside first: a later version can still recover it.
            defaults.set(data, forKey: Self.prefix + "unreadable." + key)
            return nil
        }
        roll = load("roll") ?? Preset.sections[0].presets[1].config
        versus = load("versus") ?? Versus()
        systems = load("systems") ?? Self.starterSystems
        history = load("history") ?? []
        encounters = load("encounters") ?? []
        completedLessons = load("completedLessons") ?? []
        hasSeenWelcome = load("hasSeenWelcome") ?? false
        tipsHidden = load("tipsHidden") ?? false
        lesson = load("lesson")
        // Reopen a lesson where it was: its tab, and its mechanic in Design.
        if let active = lesson {
            tab = active.tab ?? (active.mechanicID == nil ? tab : .design)
            selection = active.mechanicID
        }
        // A lesson saved by a version that no longer has it: put back what it replaced.
        if let stale = lesson, Lesson.find(stale.id) == nil {
            roll = stale.stashedRoll
            versus = stale.stashedVersus
            lesson = nil
            store(roll, "roll")
            store(versus, "versus")
            defaults.removeObject(forKey: Self.prefix + "lesson")
        }
    }

    // MARK: Actions

    @discardableResult
    func rollDice() -> HistoryEntry {
        let entry = HistoryEntry(config: roll, result: Roller.roll(roll))
        history.insert(entry, at: 0)
        if history.count > Self.historyLimit { history.removeLast() }
        return entry
    }

    /// Saves a battle; saving under an existing name updates that encounter.
    func save(_ battle: Battle, named name: String) {
        if let i = encounters.firstIndex(where: { $0.name == name }) {
            encounters[i].battle = battle
            encounters[i].date = Date()
        } else {
            encounters.insert(SavedEncounter(name: name, battle: battle), at: 0)
        }
    }

    /// The mechanic open in the Design tab.
    var selection: SavedMechanic.ID?

    /// Saves a quick roll into the built-in "Saved rolls" system.
    func save(_ config: RollConfig, named name: String) {
        add(SavedMechanic(name: name, text: Notation.format(config)), to: Self.savedRollsID)
    }

    /// Opens a quick roll in the Design tab as a new mechanic.
    func design(_ config: RollConfig) {
        let mechanic = SavedMechanic(name: Notation.format(config), text: Notation.format(config.mechanic))
        add(mechanic, to: Self.savedRollsID)
        selection = mechanic.id
        tab = .design
    }

    func add(_ mechanic: SavedMechanic, to system: DesignSystem.ID) {
        if let i = systems.firstIndex(where: { $0.id == system }) {
            systems[i].mechanics.append(mechanic)
            return
        }
        if !systems.contains(where: { $0.id == Self.savedRollsID }) {
            systems.insert(DesignSystem(id: Self.savedRollsID, name: "Saved rolls"), at: 0)
        }
        systems[systems.firstIndex { $0.id == Self.savedRollsID }!].mechanics.append(mechanic)
    }

    /// Starts a mechanic in `system`, or in the system of whatever is open,
    /// or in the first design system (never "Saved rolls" unless it's all there is).
    func newMechanic(in system: DesignSystem.ID? = nil, from template: Template? = nil) {
        let target = system
            ?? mechanicIndex(selection).map { systems[$0.system].id }.flatMap { $0 == Self.savedRollsID ? nil : $0 }
            ?? systems.first { $0.id != Self.savedRollsID }?.id
            ?? { systems.append(DesignSystem(name: "My designs")); return systems.last!.id }()
        let mechanic = SavedMechanic(name: template?.name ?? "New mechanic",
                                     text: template?.text ?? "roll = 2d6\n\nresult = roll\n\nSuccess: result >= 8\nFailure: otherwise")
        add(mechanic, to: target)
        selection = mechanic.id
    }

    func newMechanic(from template: Template) { newMechanic(in: nil, from: template) }

    /// Copies a mechanic as a linked variant, right after it, and opens the copy.
    func branch(_ id: SavedMechanic.ID) {
        guard let i = mechanicIndex(id) else { return }
        var copy = systems[i.system].mechanics[i.mechanic]
        copy.variantOf = copy.variantOf ?? copy.id
        copy.id = UUID()
        copy.name += " (variant)"
        systems[i.system].mechanics.insert(copy, at: i.mechanic + 1)
        selection = copy.id
    }

    func move(_ id: SavedMechanic.ID, to system: DesignSystem.ID) {
        guard let i = mechanicIndex(id), systems[i.system].id != system else { return }
        let mechanic = systems[i.system].mechanics.remove(at: i.mechanic)
        add(mechanic, to: system)
    }

    func delete(_ id: SavedMechanic.ID) {
        guard let i = mechanicIndex(id) else { return }
        systems[i.system].mechanics.remove(at: i.mechanic)
        if selection == id { selection = nil }
    }

    /// Finds a saved mechanic by id, for editing in place.
    func mechanicIndex(_ id: SavedMechanic.ID?) -> (system: Int, mechanic: Int)? {
        for (s, system) in systems.enumerated() {
            if let m = system.mechanics.firstIndex(where: { $0.id == id }) { return (s, m) }
        }
        return nil
    }

    static let savedRollsID = UUID(uuidString: "D1CE0000-0000-0000-0000-000000000001")!

    /// First launch: an empty "Saved rolls" and an "Examples" system holding every template.
    static var starterSystems: [DesignSystem] {
        [DesignSystem(id: savedRollsID, name: "Saved rolls"),
         DesignSystem(name: "Examples", notes: "Built-in templates. Edit them freely, or branch a variant.",
                      mechanics: Template.all.map { SavedMechanic(name: $0.name, text: $0.text) })]
    }

    func open(_ config: RollConfig) {
        roll = config
        tab = .roll
    }

    // MARK: Persistence

    private let defaults: UserDefaults
    private static let prefix = "dicey."

    private func store(_ value: some Encodable, _ key: String) {
        defaults.set(try? JSONEncoder().encode(value), forKey: Self.prefix + key)
    }
}
