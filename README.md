# Dicey 🎲

Dicey is an on-device dice probability tool for tabletop RPG designers, Game Masters and players. Roll and analyse any quick roll, from a single d20 check to an exploding success pool, and see its exact odds. When you're ready to go further, design your own resolution mechanics from blocks (or write them as text), then tune them with an odds grid, a solver and design targets.

While Dicey is available on the App Store for a small one-time fee to help cover development and maintenance costs, the entire source code is open source. You are encouraged to explore, fork and use the code to build your own tools!

## ✨ Features

### Exact odds
Dicey calculates probability distributions exactly, not by rolling thousands of times and estimating. The numbers are precise and don't shift when you tweak a setting. A few very large pools, such as keeping 5 of 10 exploding d10s, have too many combinations to enumerate. Those fall back to a 50,000-roll simulation, and the app tells you when it does.

### Every common mechanic
* **Dice:** d4, d6, d8, d10, d12, d20, d100, Fudge/Fate dice (dF), and any custom size from d2 to d1000. Mix them freely.
* **Keep or drop** the highest or lowest dice (advantage, 4d6 drop lowest, step dice).
* **Reroll** low results once (Great Weapon Fighting) or until they come up higher.
* **Exploding dice** on the highest face or on any result at or above a number, up to ten times in a row.
* **Success-counting pools:** count dice that show a number or higher (World of Darkness, Shadowrun, Blades in the Dark). In these pools each explosion adds an extra die.
* **Modifiers and goals:** add a bonus, then set a goal such as "at least 15" or "at most 45".

### Answers in plain words
* The headline answers the question directly: "79.8% chance of 15 or more", or "Averages 12.2" when no goal is set.
* Drag across the chart to see the chance of any result exactly, or at least or at most.
* **Find a target:** pick a chance, such as 65%, and Dicey tells you the target number that gives it.
* **Odds for every result:** a full table of exact, at-least and at-most chances.

### Design your own mechanics
The Design tab is a workbench for resolution mechanics, especially the non-d20 kind no other tool handles well. A mechanic is built in four layers, each a colour-coded set of blocks:

* **Params:** numbers you vary, like a bonus, a difficulty or a pool size.
* **Dice pools:** named groups of dice with their own rules. Pools can include custom faces like `d{0,0,1,1,2,3}`, or take their size from a param.
* **Readings:** numbers read from the pools. These can be sums, the highest or lowest few dice, a count of dice showing a face, or the size and face of the largest matching set, combined with `+ − ×`, `min`, `max` and `abs`.
* **Outcomes:** named bands such as *Critical success* or *Partial success*, checked in order. The first band that matches is the result.

Every mechanic has a matching text form, and you can switch between blocks and text at any time:

```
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
```

The analysis shows how often each outcome happens, with the result chart split by outcome. Sliders let you try param values without changing your defaults, and **Roll once** plays a test roll. Then come the design tools:

* **Odds grid:** how the chance of an outcome changes across two params, as a heat map. A single param gives you a progression table.
* **Solve:** which value of a param gets an outcome closest to the chance you want.
* **Targets:** checks like "Success 60–70% when skill = 3". Each one shows pass or fail live as you edit.
* **Feel:** how swingy the result is, and how much one step of each param is worth.
* **Compare:** this mechanic beside its variants. **Branch** a mechanic to try an idea without losing the original.
* **Over time:** what happens across many rolls.
  * **Out of N rolls:** for example, the chance of at least 3 successes in 5 attempts.
  * **Race the clocks:** roll until a progress clock or a danger clock fills, with how many segments each outcome ticks. It shows who wins and how many rolls it usually takes, which suits skill challenges, extended tests and racing clocks.
* **Share as image:** a branded card with the mechanic, its odds and its chart.

Mechanics live in **systems**, so a whole homebrew game can be kept together. Eleven templates (a d20 attack, duality dice, 2d6 moves, highest die with criticals, net successes with botches, matching sets, step dice, degrees of success, roll-under tiers, trait and wild dice, and custom dice) are there to explore and branch. Any quick roll can be opened in Design with one tap.

### Versus and battles
Put two rolls head to head, such as an attacker against a defender, with each side's full set of rules. See who wins how often, choose how ties are settled, and read the spread of victory margins.

Switch to **Battle** to balance an encounter. Each side has:

* hit points;
* a number of attacks a round;
* an attack roll, which can be any mechanic from Design (a d20 attack is built in);
* the damage each outcome deals, e.g. `1d8+3` on a hit and `2d8+3` on a critical.

Dicey works out exactly:

* how often each side wins, with a choice of who acts first;
* the damage each side deals a round;
* by which round each side usually drops the other, with a chart of the chance of being down by each round.

Name each side, then keep the results for reference:

* **Encounters:** save the battle under a name and reopen it later. Saving under an existing name updates it.
* **Share:** send a picture of the result, chart and setup, plus the same details as text, to Notes, Files, Messages or a printer.

### Learn as you go
New to Dicey? A welcome screen offers three tracks, and every tab has a **?** that opens the Learn page:

* **Just roll** (3 lessons): your first roll, advantage versus a flat bonus, and finding the right difficulty.
* **Check a system's odds** (4 lessons): success pools, exploding dice, head to head, and saving rolls to compare.
* **Design my own** (6 lessons): blocks and text, naming outcomes, params and the odds grid, design targets, balancing a fight, and skill challenges with clocks.

Lessons run inside the real app. A guide card says what to do next and a ring highlights the control to use, and each step moves on once you've done it; **Show me** does it for you. Lessons leave your own roll and matchup as they were, design lessons add their examples to a "Tutorial" system, and a lesson in progress picks up where you left off. Finishing a lesson goes straight on to the next one in its track; **Skip** jumps to the next lesson or ends the tutorial. Each tab also shows a one-time tip, which you can turn off from the Learn page.

### Presets and history
Start from presets for popular systems (d20 checks, advantage, ability scores, 2d6 moves, Fate, d10 and d6 success pools, percentile skills, step dice). Every roll you make is kept in History; tap one to open it again. Dicey keeps your work on your device between launches, including your current roll and Versus matchup, saved rolls, systems and mechanics, saved encounters, history, and how far you've got in the tutorial.

### Made for any screen
On narrow screens everything sits in one column. On wide ones, like iPad or the iPhone Duo's inner screen, the roll builder and the analysis sit side by side.

## 🔤 Dice notation

Type a roll into the field at the top of the Roll tab. Dicey uses the modifiers popularised by Foundry VTT:

| Notation | Meaning |
|----------|---------|
| `3d6+2` | Roll three d6 and add 2. Dice of different sizes can be mixed: `1d8+1d10`. |
| `d%`, `dF` | A d100, a Fudge/Fate die. |
| `4d6kh3`, `2d20kl1` | Keep the highest 3, keep the lowest 1. |
| `4d6dl1`, `4d6dh1` | Drop the lowest 1, drop the highest 1. |
| `2d6r<=2` | Reroll 2 or less, once. |
| `2d6rr<=2` | Reroll 2 or less until the die shows higher. |
| `3d6x`, `1d10x>=9` | Explode on the highest face, or on 9 or more. Each explosion adds a die. `!` also works. |
| `2d6!!` | Explode by adding into the same die. |
| `5d10cs>=8`, `6d6cs=1` | Count the dice showing 8 or more, or exactly 1. |
| `3d{0,0,1,1,2,3}` | Dice with custom faces. |
| `1d20+5 >= 15` | A goal, separated from the roll by a space. Also `<=`, `>` and `<`. |

Modifiers can follow any dice term, but they apply to the whole pool. In a mechanic, `(skill)d6` takes the number of dice from a param. The text view's **Syntax** panel lists everything else.

## 💻 How it's built

* 100% SwiftUI with Swift Charts, TipKit and the Observation framework. Requires iOS 17.6 or later.
* `Dicey/Core` has no UI code:
  * `Dice`: dice and their rules.
  * `RollConfig`: quick rolls.
  * `Mechanic`: the four-layer model and its compiled form.
  * `Notation`: the parser and formatter for both quick rolls and mechanics.
  * `Engine`: the exact calculator (see below).
  * `Distribution`: a probability distribution over whole-number results.
  * `Encounters`: battles, races and "out of N rolls", calculated exactly by tracking damage taken or clock segments roll by roll.
  * `Roller`: real dice, using the same rules and compiled readings as the calculator.
  * `Presets`: quick rolls from popular systems and the mechanic templates.
  * `Lessons`: the tutorial's tracks and lessons. Each step waits until the app's state shows it was done, and a lesson puts back the roll and matchup it replaced when it ends.
  * `AppModel`: app state, saved to UserDefaults. Mechanics are stored as their text.
* **How the engine works:**
  1. Each die is folded into the values it leaves in the pool, including rerolls and explosions.
  2. Each pool is reduced to only what the readings need from it, such as its sum, its highest die, or how many 6s it shows.
  3. Every combination of pool states is run through the compiled readings and outcomes.

  Sums and counts use fast convolution, and keep/drop and matching sets track sorted values. Anything too large falls back to simulation.
* `Dicey/UI` holds the theme, shared controls and the screens: Roll, Versus with its Battle mode, Design (in `UI/Design`) and History. `Tutorial.swift` has the welcome screen, the Learn page, the guide card and highlight ring, and the tab tips.
* `DiceyTests` holds Swift Testing tests. They check the exact odds against values worked out by hand and against the real roller, so the maths and the dice can't drift apart. `LessonTests` plays every lesson through with **Show me** to confirm each step completes and that the user's own roll and matchup come back unchanged.

## 🚀 Installation & Usage

1. Clone the repository.
2. Open `Dicey.xcodeproj` in Xcode 26 or later.
3. Build and run the **Dicey** scheme on an iOS Simulator or device.
4. Run the tests with ⌘U, or from the command line:

   ```bash
   xcodebuild test -project Dicey.xcodeproj -scheme Dicey -destination 'platform=iOS Simulator,name=iPhone 17'
   ```

## 📄 License

**MIT License**

Copyright (c) 2026 Zhi Zheng Yeo 

Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
