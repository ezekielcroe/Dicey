# Deslopify report: Dicey

## Round 5: in-app tutorial

- **Added:** 13 hands-on lessons in three tracks, a welcome screen, a Learn page (the **?** on every tab), a guide card with highlight rings and auto-scroll, and one-time TipKit tips. The engine is `Core/Lessons.swift`; the views are in `UI/Tutorial.swift`.
- **Bug found while testing (High):** a crash when a lesson step changed. History's toolbar added and removed a bare `Button` inside an `if`, and the new shared Learn button sat in a second toolbar built from `ToolbarItem`s; SwiftUI crashed when merging the two after a rebuild. Fixed: every toolbar item is now a stable `ToolbarItem`, and History's Clear is disabled rather than removed when empty.
- **Fixed while testing:**
  - A resumed lesson now reopens on its tab and mechanic (before, it reopened on the Roll tab).
  - The guide card now shows on Design's empty screen too.
  - A design target's bounds no longer squeeze on the outer screen.
- **Flaky test fixed:** `dropCountsDiceBeforeExplosions` compared doubles exactly. Dictionary order is randomised on each run, so the sums can differ in the last bit; it now compares with a tolerance.
- **Tests:** 157 cases. Every lesson is played through with Show me: no step may be done before the user acts, each step must complete, the user's roll and matchup must be restored, and the figures quoted in lesson text are checked against the engine.

## Round 4: pre-release crash hunt

Prompted by a crash when removing every die on the Roll tab. Mode: clean and fix. Scope: every screen, with a focus on anything that can crash or hang.

**Bugs found and fixed**

| Severity | What happens | Where | Status |
|----------|--------------|-------|--------|
| High | Removing the last die of a kind (e.g. emptying the pool) crashed the app. The pool helper was named `remove(at:)`, the same as Swift's array method, so its own call to remove the group called itself forever. | `Dice.swift`, Roll/Versus/Design pools | Fixed: renamed `removeDie(at:)`, also ignores stale taps |
| High | Setting a design target's lower bound above its upper bound crashed (an invalid range was built). | Design tools, Targets | Fixed: each bound stops at the other; checks no longer build a range |
| Medium | A param value outside −999…9999, possible via the text form, crashed the param block's range steppers. | Design, Params block | Fixed: steppers widen to include the value |
| Medium | A reading pointing at a deleted pool could crash the calculator once a param took that pool's name. | Mechanic compiler | Fixed: reported as an issue ("…is read like a pool of dice, but it isn't one") |
| Medium | An attack roll with a mistake left Battle spinning forever. | Versus, Battle | Fixed: shows what's wrong and where to fix it |
| Medium | Saved data that couldn't be read (e.g. after a future format change) would be overwritten by the next save. | `AppModel` persistence | Fixed: unreadable data is set aside under `dicey.unreadable.<key>` |
| Low | Quick rolls force-unwrapped their compiled program, and a zero-sided die would trap if ever rolled. | `Roller`, `DieKind` | Fixed: safe fallbacks |

**Cleanup (behaviour-preserving)**
- Two share-card renderers merged into one `renderedImage` helper.
- Two "first step reaching X%" helpers (battles and races) merged into `[Double].step(reaching:)`.
- Dead-code scan: nothing unused remains. No TODOs, debug prints or leftover files.

**Tests:** 136 cases, up from 129. New regression tests cover emptying a pool, an empty roll through every layer, crossed target bounds, a param read as a pool, a broken attack, and setting aside unreadable data.

**Not changed:** the `try?` calls left in place are deliberate fallbacks (default presets, notation that won't parse while being typed); none hide a failure the user needs to see.

## Round 3: encounters and sessions

- **Battle mode** (Versus): two sides with HP, attacks per round, any mechanic as the attack and damage per outcome. Win chances and rounds-to-drop are exact: damage taken is tracked round by round, up to 60 rounds.
- **Over time** (Design tools): "out of N rolls" (binomial) and progress-vs-danger clock races, calculated exactly by tracking every pair of clock values.
- **Saving and sharing battles:** named encounters are saved on the device and can be reopened from Versus. The share card and its matching text include the setup, so a result can be reproduced later. The text is built in `BattleResult.report`, which is tested.
- **Saved-data compatibility:** `Versus` and `SavedMechanic` now decode missing fields as defaults, so data from 2.0 loads. Tests cover both.
- **Tests:** 127 cases, up from 113. New ones check battles, races and binomials against hand-worked answers.
- **Limit:** battles are one side against one side. A group is modelled as one side with several attacks and pooled HP, so focus fire and dropping one member at a time aren't modelled.

## Round 2: the mechanic designer

Following the first round, Dicey gained a mechanic designer:
- A four-layer mechanic model with a text grammar.
- A general exact engine.
- The Design tab, with blocks and text views.
- Design tools: odds grid, solve, targets, feel, compare and share.

The cleanup in this round:
- **One rules model, one engine.** Keep, reroll and explode live in `DiceRules`, used by quick rolls and mechanic pools alike. Quick rolls are converted to mechanics and go through the same `Engine` and `Roller`. `Probability.swift`, `DieRules.swift` and the Compare tab were removed and their roles absorbed.
- **One compiled form.** Readings and outcomes compile once into a `Program`. The exact engine and the real roller both run it, and tests check that they agree for every template.
- **Behaviour change:** `x` now explodes into extra dice, as in Foundry and Roll20, and `!!` adds into the same die. Sums are unchanged; only keep/drop combined with explode reads differently. Drop modes (`dl`/`dh`) are kept as written rather than rewritten as keep.
- **Dead code removed:** `Distribution.shifted` and `RollConfig.add`.
- **Tests:** 114 cases, up from 58, including every template checked against a seeded roller, grammar round-trips, line-numbered errors, sweeps and metrics.
- **Known limits:**
  - About 12 or more dice using matching sets, or very large keep pools with explosions, fall back to simulation (shown in the UI).
  - "Natural 20" crits can't be detected once extra dice are added to the d20, because outcomes read results rather than individual dice.
  - Symbol dice (faces carrying several symbols) are deferred.

## Summary

Dicey is an iOS dice-probability tool for tabletop RPG designers, GMs and players. This pass ran after a major rewrite. You asked for a feature review, a brand-driven UI pass with iPhone Duo support, then this cleanup. So the "map" phase covered the old code (to decide what to keep) and the new code (to clean it).

**Scope and assumptions.** Mode: *clean and fix*. Your brief said to remove dead code, improve the design of the code, comment the clever parts and cut the code down, so I skipped the intake questions. Critical flows assumed: building a roll and reading its odds, rolling, Versus, saving/comparing, and history.

**State before.** About 3,000 lines of Swift. Odds came from a 20,000-roll Monte Carlo simulation (±0.7% noise, different numbers on every change). The same feature was implemented three or four times: the dice bar ×3, the "does this result pass?" check ×3, debounced simulation in four view models, and two partial pool editors. Nothing persisted across launches. The project carried an empty bridging header and an empty `Info.plist` wired into its build settings. There were no tests.

**State after.** About 2,470 lines of app code plus about 300 lines of tests, with considerably more features (see README). The old 20,000-roll Monte Carlo is gone: odds are calculated exactly, and simulation is kept only as a fallback for pools too large to enumerate. There's one pool editor, one distribution type and one source of truth for die rules (`DieRules.swift`), shared by the exact calculator and the roller. No build warnings.

## How to run and verify

- Run: open `Dicey.xcodeproj`, choose the **Dicey** scheme, and run on any iPhone/iPad simulator.
- Test: press ⌘U in Xcode, or run:
  `xcodebuild test -project Dicey.xcodeproj -scheme Dicey -destination 'platform=iOS Simulator,name=iPhone 17'`

## Changes made

These are uncommitted on branch `main2`. Nothing has been committed or pushed.

1. **Rewrite (features + UI).** Replaced `Core/Engine`, `Core/Models`, `Core/Shapes`, `Features/*`, `Shared/*` and `ContentView.swift` with `Core/` (model, notation, exact calculator, roller, presets, app state) and `UI/` (theme, shared controls, one pool editor, four screens).
2. **Dead project config removed** (behaviour-preserving). Deleted the empty `Dicey-Bridging-Header.h` and the empty `Info.plist`, and removed their `SWIFT_OBJC_BRIDGING_HEADER`, `INFOPLIST_FILE` and folder-exception entries. Xcode already generates the Info.plist from build settings.
3. **Test target and shared scheme added.** Added a `DiceyTests` target and `xcshareddata/xcschemes/Dicey.xcscheme`, so ⌘U and `xcodebuild test` work on any machine.
4. **Saving made resilient** (bug-proofing). Rolls are stored as their notation text (`"2d20kh1+5 >= 15"`), not field by field, and the roll, Versus, saved rolls and history each live under their own key. Before this, one unreadable value, such as after a future model change, would have silently reset everything, saved rolls included.
5. **Cancelled calculations now stop.** Large pools (e.g. 100d100) kept convolving after you'd changed the roll; they now stop as soon as the roll changes.
6. **De-duplication.** One `EmptyState` view for Compare and History. One `diceyAxes()` modifier for the three charts. The chart gradient is now taken from the theme colours rather than repeated hex values. The rounded font is set once at the app root instead of on every text style.
7. **Information that was computed but never shown is now shown.** Rerolled dice get a small arrow on the roll strip and in history.
8. **Docs.** Updated the README for the new features and tests. Edited one line of `PrivacyPolicy.md`, because the app now *stores* rolls on the device (see Questions).

## Bugs found

| Severity | What happens | Where | Status |
|----------|--------------|-------|--------|
| High | Any future change to the saved data format would silently erase saved rolls and history | `AppModel` persistence | Fixed (change 4) |
| Medium | Changing a very large pool left old calculations running in the background, draining battery | `Probability.exact` | Fixed (change 5) |
| Medium | (Old app) Odds shifted by up to ~1% each time a setting changed, because they were re-simulated | old `MonteCarloEngine` | Fixed by the exact engine |
| Medium | (Old app) The keep-amount stepper allowed more dice than the pool held after dice were removed | old `ControlsSection` | Fixed: an oversized keep now means "keep all" |
| Low | (Old app) Target Finder and Opposed ignored reroll/keep rules their own pools could need | old Target Finder / Opposed | Fixed: both use the full editor |
| Low | A blank side name in Versus read as " wins" | Versus | Fixed: shows "Unnamed wins" |
| Low | Bars didn't draw on the new chart (numeric axis plus ratio widths) | `DistributionChart` | Fixed during the UI pass |

## Questions for you

1. **Privacy policy.** It said Dicey "does not … store" data. Saved rolls and history are now stored on the device, so I changed that bullet to say exactly that. Please check you're happy with the wording before the next App Store submission.
2. **"Count target face" was replaced** by success counting ("count dice showing N or more"). That covers dice pools like World of Darkness, Shadowrun and Blades, but not counting an exact middle face (e.g. "how many 3s"). Is that loss acceptable, or should success counting also offer "exactly N"?
3. **Dark mode only.** The brand is a night table and the gradient curve only reads well on dark, so the app forces dark appearance. Say if you want a light theme.
4. **Untracked helper files.** `FullProjectSource.txt` (a generated dump of the old code) and `mergecode.py` are untracked. Keep them, delete them, or add them to a `.gitignore`? The repo also has no `.gitignore`, so Xcode's per-user `xcuserdata` is committed.

## Tests added

58 Swift Testing cases in `DiceyTests/`:
- **Known values**: 4d6 drop lowest, advantage/disadvantage, Fate, reroll once and until higher, exploding d6, success pools, modifiers, and probabilities summing to 1.
- **Exact matches the roller**: 11 pools covering every mechanic and combination. Each is rolled 40,000 times with a fixed seed and compared value by value. This test keeps the maths and the real dice from drifting apart.
- **Roller**: keep/drop picks the right dice, reroll-until-higher never leaves a low face, and explosion chains stop at the cap.
- **Analysis**: contests and tie rules, target finder, percentiles, and trimming explosion tails from charts.
- **Notation**: round-trips, aliases (`d%`, `dl`, `!`, `≥`), the goal-vs-explosion spacing rule, every preset parses, and 14 malformed inputs are rejected with a message.
- **Saving**: notation-based storage, unreadable data, state surviving a relaunch, and the history cap.

## Remaining cleanup

- The app icon set has a macOS slot holding a duplicate of the iOS icon, and the root folder has two copies of the icon art. Harmless, so I left them, since they're your design assets.
- `Launch.storyboard` uses a purple background (#704F83) that doesn't quite match the new night-indigo theme. Small, but it's a visual choice for you.
- Template build settings for macOS/visionOS (`MACOSX_DEPLOYMENT_TARGET`, `XROS_DEPLOYMENT_TARGET`, `ENABLE_APP_SANDBOX`, etc.) are unused by this iOS-only app. They're harmless, so I left them rather than churn the project file.

## UX/UI recommendations

Done in this pass:
- Brand identity from the icon: a night-indigo table, cyan (d6) and amber (d20) as the two pool colours, and the magenta→violet→green curve kept for distributions only. SF Rounded throughout.
- Answers as plain sentences ("79.8% chance of 15 or more", "8 in 10 rolls land from 12 to 24") instead of stat tiles.
- Drag across the chart to read "exactly / or more / or less" for any result.
- Two-column layouts on wide windows (iPhone Duo inner screen, iPad) and one column on the outer screen; verified on the iPhone Duo simulator in both postures. The app already avoided every legacy API that blocks resizing.

Open for discussion:
- **Small (effort S):** let the dice tray wrap onto two lines in the narrow builder column, so dF and dN aren't hidden behind a horizontal scroll.
- **Medium (M):** share a roll as an image or a link (useful for GMs posting odds to a group chat).
- **Medium (M):** iCloud sync for saved rolls. This would need the privacy policy updated again.
