//
//  Presets.swift
//  Dicey
//
//  Starting points: quick rolls from popular game systems, and mechanic
//  templates that show off what the designer can build.
//

import Foundation

nonisolated struct Preset: Identifiable, Sendable {
    let name: String
    let detail: String
    let notation: String
    var id: String { name }
    var config: RollConfig { (try? Notation.parse(notation)) ?? RollConfig() }

    static let sections: [(title: String, presets: [Preset])] = [
        ("d20 systems", [
            Preset(name: "Ability check", detail: "d20 plus a bonus against a DC", notation: "1d20+5 >= 15"),
            Preset(name: "Advantage", detail: "Roll two d20s, keep the higher", notation: "2d20kh1+5 >= 15"),
            Preset(name: "Disadvantage", detail: "Roll two d20s, keep the lower", notation: "2d20kl1+5 >= 15"),
            Preset(name: "Ability scores", detail: "4d6, drop the lowest", notation: "4d6kh3"),
            Preset(name: "Fireball", detail: "8d6 fire damage", notation: "8d6"),
            Preset(name: "Great weapon fighting", detail: "Reroll 1s and 2s once", notation: "2d6r<=2"),
        ]),
        ("2d6 and d6 pools", [
            Preset(name: "2d6 move", detail: "10+ is a full hit, 7–9 a partial hit", notation: "2d6+1 >= 10"),
            Preset(name: "Action roll", detail: "Highest die counts; 6 is a full success", notation: "3d6kh1 >= 6"),
            Preset(name: "Hits on 5+", detail: "Count dice showing 5 or 6", notation: "8d6cs>=5 >= 3"),
            Preset(name: "Exploding d6", detail: "Sixes roll again and add", notation: "1d6x >= 4"),
        ]),
        ("Other systems", [
            Preset(name: "Fate", detail: "Four Fudge dice plus a skill", notation: "4dF+2 >= 3"),
            Preset(name: "d10 success pool", detail: "8+ succeeds, 10s roll again", notation: "5d10x>=10cs>=8 >= 2"),
            Preset(name: "Percentile skill", detail: "Roll under your skill", notation: "1d100 <= 45"),
            Preset(name: "Step dice", detail: "Two dice of different sizes, keep the higher", notation: "1d8+1d10kh1 >= 7"),
        ]),
    ]
}

/// A mechanic to start a design from. Names describe the mechanic, not a product.
nonisolated struct Template: Identifiable, Sendable {
    let name: String
    let detail: String
    let text: String
    var id: String { name }

    static let all: [Template] = [
        Template(name: "Duality dice", detail: "Two d12s are added; which one is higher sets the tone", text: """
            param bonus = 2 in -5...10
            param dc = 12 in 5...30

            hope = 1d12
            fear = 1d12

            total = hope + fear + bonus

            Critical success: hope == fear
            Success with hope: total >= dc and hope > fear
            Success with fear: total >= dc
            Failure with hope: hope > fear
            Failure with fear: otherwise
            """),
        Template(name: "d20 attack", detail: "Hit on the armour class or more; a natural 20 is a critical", text: """
            param bonus = 5 in -5...15
            param ac = 15 in 5...30

            die = 1d20

            result = die + bonus

            Critical hit: die == 20
            Hit: result >= ac and die > 1
            Miss: otherwise
            """),
        Template(name: "2d6 moves", detail: "10+ is a strong hit, 7–9 a weak hit", text: """
            param stat = 1 in -2...3

            roll = 2d6

            result = roll + stat

            Strong hit: result >= 10
            Weak hit: result >= 7
            Miss: otherwise
            """),
        Template(name: "Highest die with criticals", detail: "Read the best d6; two 6s is a critical", text: """
            param rating = 2 in 1...6

            pool = (rating)d6

            top = highest(pool)

            Critical: count(pool == 6) >= 2
            Full success: top == 6
            Partial success: top >= 4
            Failure: otherwise
            """),
        Template(name: "Net successes with botches", detail: "8+ is a success, each 1 cancels one", text: """
            param dice = 6 in 1...12

            pool = (dice)d10

            hits = count(pool >= 8)
            ones = count(pool == 1)
            result = hits - ones

            Botch: hits == 0 and ones > 0
            Success: result >= 1
            Failure: otherwise
            """),
        Template(name: "Matching sets", detail: "Look for dice showing the same face", text: """
            param dice = 7 in 2...10

            pool = (dice)d10

            size = width(pool)
            face = height(pool)
            result = size

            Wide and high: size >= 3 and face >= 8
            Match: size >= 2
            No match: otherwise
            """),
        Template(name: "Two highest step dice", detail: "Mixed die sizes; add the best two", text: """
            param difficulty = 11 in 3...20

            pool = 1d6+1d8+1d10

            result = highest(pool, 2)

            Success: result >= difficulty
            Failure: otherwise
            """),
        Template(name: "Degrees of success", detail: "Beat the DC by 10 for a critical; miss by 10 for a fumble", text: """
            param bonus = 7 in -2...25
            param dc = 20 in 5...40

            die = 1d20

            result = die + bonus

            Critical success: result >= dc + 10
            Success: result >= dc
            Failure: result > dc - 10
            Critical failure: otherwise
            """),
        Template(name: "Roll-under tiers", detail: "Roll under the skill; a half or a fifth is better", text: """
            param skill = 50 in 1...99

            die = 1d100

            Extreme success: die * 5 <= skill
            Hard success: die * 2 <= skill
            Success: die <= skill
            Failure: otherwise
            """),
        Template(name: "Trait die and wild die", detail: "Both explode and add; keep the better", text: """
            param target = 4 in 2...12

            trait = 1d8!!
            wild = 1d6!!

            result = max(trait, wild)

            Raise: result >= target + 4
            Success: result >= target
            Failure: otherwise
            """),
        Template(name: "Custom dice", detail: "Dice with your own faces", text: """
            param dice = 3 in 1...8
            param need = 3 in 1...12

            pool = (dice)d{0,0,1,1,1,2}

            result = pool

            Success: result >= need
            Failure: otherwise
            """),
    ]
}
