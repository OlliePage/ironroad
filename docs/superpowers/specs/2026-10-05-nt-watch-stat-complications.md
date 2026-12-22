# Watch complications for whichever stat the player wants

**Status (22 December 2026):** Built. The first version was made on PR #326 on 15 October, and PR #426 contains and finishes it. It still needs a Mac build and a look on a real Watch: see "What is left" at the end. The brief below is kept as it was written on 5 October.

**Choices made on 22 December, by Claude under Ollie's instruction to use initiative; Ollie may overrule:**

1. Hitpoints is included. Ollie asked for "whatever stat the user wants", and it is one of the four numbers in the resource bar. It is always the full figure, or a dash during an open fight, so it changes only with lifting levels or body weight.
2. One list, called Stats, offers everything. The separate Power, Energy and Kinetics complications stay.
3. Those three look and open the same whichever way they are added.
4. A new Stats slot starts on Total level, as before.

## Summary

Ollie wants the Watch to lead with Power everywhere, as it now does, while letting the player put any stat they care about on their watch face, Total level included, so one face can show several. Most of this already exists in code: a configurable "Skills" complication offers Total level, the lowest skill and each of the fifteen skills, and Power, Energy and Kinetics are separate complications. What is missing is Hitpoints (the fourth number in the resource bar), a single clear place to choose among all of them, and proof that Ollie has actually seen it on a Watch. This card closes those gaps. It has no blocking dependency, but its physical proof needs a paired Watch.

## What the player sees today

This is not an audit finding; it comes from Ollie's 4 October ruling. It is worth stating plainly because the request may already be met in code but not yet seen.

- **What is on the face editor today.** Under Ironroad, four complications: Power, Energy, Kinetics, and Skills. Skills is configurable: `WatchSkillComplicationChoice` (`Apps/WatchComplicationSupport/WatchSkillComplication.swift:8-32`) has 17 cases, Total level, Lowest skill and the fifteen skills. watchOS has no configuration screen, so each choice is its own entry in the face editor (`IronroadSkillComplicationProvider.recommendations()`, `Apps/WatchComplications/IronroadComplications.swift:100-105`), and each placed one remembers its own choice, so a face can hold several. A new one starts on Total level, never lowest (`IronroadSkillComplicationIntent`, same file). Total level is `HeadlineNumbers.totalLevel`, the sum of all fifteen levels.
- **What PR #285 and PR #297 changed.** #285 made Power level the headline (F03); #297 (node `sh-headline-everywhere`, merged) made the Watch Home, the phone widget and the Power complication lead with Power through one shared `HomeHeadline`. In the complication code that is `WatchComplicationReading.headline(_:at:)` and the fitness complication's title, which now reads `HomeHeadline.primaryShortTitle` ("Power") (`Apps/WatchComplicationSupport/WatchComplicationData.swift:5-14,66-72`). The commit that did it, `4253c6d4`, also records "Power leading Home" in `docs/product/2026-09-13-watch-complications.md`'s spec. Neither changed the Skills complication, which kept its Total level choice. The roadmap summary for #297 says so: "The Watch's configurable Skill complication already offers Total level."
- **What is not offered.** Hitpoints. The Watch's own resource island shows four numbers, Hitpoints, Power level, Energy and Kinetics (`Apps/watchOS/WatchResourceIsland.swift:19-35`); three have complications and Hitpoints does not. Nothing else that the player would call a stat is missing: skills, total, lowest, Power, Energy and Kinetics are all there.
- **Whether Ollie has seen it.** The Skills complication is on roadmap node `sh-complication-skill-picker`, status merged, not live. I found no record that it was installed on a physical Watch or that Ollie reviewed it on a face; the 13 September token art (`sh-complication-art`) is likewise "awaiting Ollie's review". [ASSUMPTION] he has not yet seen the Skills picker, which would explain the 4 October ruling asking for something that exists.
- The Watch Settings guide already says "Skills offers each skill, Total level or Lowest skill" (`Apps/watchOS/WatchSettingsScreen.swift:64`), so a player is told, but only on the Watch.

There are no audit captures for this. Canvas artboard: none; [ASSUMPTION] add one for the face editor once captured. Captures of a Watch face need the Watch simulator or a paired Watch.

## Ollie's decisions

- 4 October 2026: "Keep it consistent but the user might want to choose a complication on the watch that is total level. So there can be many widgets on the watch to showcase whatever stat the user wants."
- 4 October 2026 (resource bar rulings): the bar shows four numbers, Hitpoints, Power level, Energy, Kinetics; this is the set of "stats" the Watch already treats as primary.
- 13 and 23 September 2026 (`docs/product/2026-09-13-watch-complications.md`): the original spec's complication is customisable, never fixed to the lowest skill; the Fitness, Energy and Kinetics art was rejected as visual treatment and redesigned as tokens (still awaiting his review on a physical face).
- 3 October 2026 rulings that bind: no accessibility work (the complication views' accessibility code was removed in #312; keep none), and Old School RuneScape conventions are intended.

## What to build

**Player-facing scope.** One obvious way to put any stat on the face: Power, Total level, Hitpoints, Energy, Kinetics, any single skill, or the lowest skill, in any combination, with Power still the default lead. Hitpoints is the one new stat. The existing Power, Energy and Kinetics complications keep working on any face where they are already placed.

**Technical approach.**

1. Confirm with Ollie first (see questions) whether the existing Skills complication, once he has it on a face, meets the request. If it does, the remaining work is the Hitpoints stat and discoverability, and the rest of this section shrinks to those two.
2. Add the stats to the one configurable complication rather than another set of fixed ones. `WatchSkillComplicationChoice` is the right place: add cases `power`, `energy`, `kinetics`, `hitpoints`. Its raw values are what each placed face stores, so existing cases must never be renamed or reordered (`AppsTests/watchOS/WatchSkillComplicationTests.swift`, "A placed watch face's stored identifiers never change", at line 67, guards this; extend it). Rename the picker's display name from "Skills" only if Ollie wants; changing the widget `kind` (`WatchSkillComplicationChoice.kind`) would drop every placed one, so do not.
3. Readings. Power, Energy and Kinetics already have readings through `WatchComplicationReader.reading(for:at:)` (`WatchComplicationData.swift`, Energy only from the iPhone-owned replica, never estimated). Route those cases to those readers from `IronroadSkillComplicationProvider`, instead of reimplementing them. Keep each stat's freshness rule: Energy goes stale after six hours, the others after one.
4. Hitpoints is a new data source. The Watch reads it from `GET /watch/character` (`SkillsAPIClient.swift:265`, `WatchCharacterPayload` with `currentHitPoints` and `maximumHitPoints`, `Sources/IronroadCore/WatchCharacterPayload.swift`), but the complication extension only has `/skills` today. Either add a character read to `WatchComplicationReader` with the same scoped cache and connection-generation guard, or add the two numbers to the shared snapshot `WatchComplicationContext` (`schemaVersion` is 2; a schema 3 would add them, and schema 1 and 2 items must stay readable, as the skill levels addition did). Prefer publishing the numbers from the app, as Energy is, if a live read from the extension is too heavy; the Watch app already holds this payload (`WatchResourceIsland`).
5. View. `WatchSkillComplicationView` already draws a token with art over a value, a rectangular slot with progress, and an inline name. Give each new stat its art (the resource island's own icons: `EquipmentWeapon`, `RecoveryEnergyBoot`, `KineticCoin`, `WatchHitPoints`) and an inline name ("Power 41", "HP 80"). Progress where one exists (Energy out of 100; Hitpoints out of maximum).
6. Settings text: update the Watch Settings guide line (`WatchSettingsScreen.swift:63-64`) to list the new choices; keep it short.
7. Data validation: reading validity rules for the new values (`WatchComplicationReading.isValid(for:)`), and keep unknown data as a dash, never a fake zero, as the existing code does.

## Out of scope

- Redesigning the token art (`sh-complication-art`).
- New stats that do not exist yet (Move Points, streaks, level-up counts).
- Phone widgets and Smart Stack layouts beyond what accessory families already give.
- Accessibility labels (none, by ruling).
- Reordering or hiding the existing fixed complications.

## Depends on and blocks

- Depends on `sh-headline-everywhere` (merged, #297): Power leads through `HomeHeadline`; this card must read Power through it, not recompute.
- Builds on `sh-complication-skill-picker` (merged) and `sh-complication` (live).
- Shares physical proof with `sh-complication-art`'s open Watch review.
- Blocks nothing.

## References

- Ollie's ruling: 4 October 2026 (above). Roadmap node `nt-watch-stat-complications`; summary of `sh-headline-everywhere`.
- Spec: `docs/product/2026-09-13-watch-complications.md` (including "Skills complication (September 23)"), `docs/superpowers/plans/2026-09-23-sh-complication-skill-picker.md`.
- Code: `Apps/WatchComplicationSupport/` (`WatchComplicationData.swift`, `WatchComplicationStore.swift`, `WatchComplicationView.swift`, `WatchSkillComplication.swift`, `WatchSkillComplicationView.swift`), `Apps/WatchComplications/IronroadComplications.swift`, `Apps/watchOS/WatchComplicationPublisher.swift`, `Apps/watchOS/WatchResourceIsland.swift`, `Apps/watchOS/WatchSettingsScreen.swift`.
- Tests: `AppsTests/watchOS/WatchComplicationTests.swift`, `AppsTests/watchOS/WatchSkillComplicationTests.swift`, `Tests/IronroadCoreTests/HomeHeadlineTests.swift`, `Tests/IronroadCoreTests/HeadlineNumbersTests.swift`.
- Visual evidence from earlier releases: `design/reviews/2026-09-13-watch-complications/README.md`, `design/reviews/2026-09-13-watch-complication-art/README.md`.
- Reference branch #286 contributed the headline change that #297 already ported (`Apps/WatchComplicationSupport/WatchComplicationData.swift`); nothing else to port.
- Related audit register: no finding; the punchcards plan names the shared headline at `docs/superpowers/plans/2026-10-03-app-audit-punchcards.md` (line 117).

## Acceptance and proof

- A player can add Total level, Power, Hitpoints, Energy, Kinetics, a chosen skill and the lowest skill to a face, several at once, each showing the right value with its own art, in circular, rectangular, inline and corner slots.
- Stats that depend on a stale or missing reading show a dash or the stale clock, as today.
- Existing placed complications are unchanged after the update (identifier guard test passes).
- Guard tests: every `WatchSkillComplicationChoice` case has a reading, a title, art and an inline name; stored identifiers unchanged; schema 1 and 2 snapshots still decode and validate; the Power choice goes through `HomeHeadline` (the existing source check on the headline surfaces should cover it).
- Captures: the face editor's list of Ironroad choices, and a face with at least three different stats, from the Watch simulator or a paired Watch, saved under `design/reviews/2026-10-05-watch-stat-complications/`. If no Watch is available the card stays at `branch`, and the PR says so.
- Release-log line for `Apps/Shared/releases.json` (Watch entry): "Put any stat on your Watch face, including Hitpoints and Total level." (66 characters).

## Open questions for Ollie

1. The Skills complication already lets you put Total level, any skill or your lowest skill on the face, and Power, Energy and Kinetics are their own complications. Have you tried it on your Watch? If it does what you meant, the only addition is Hitpoints and an easier way to find the choices.
2. Do you want Hitpoints as a complication at all? It changes with fights, so it will often be out of date between refreshes.
3. Should Power, Energy and Kinetics also appear inside the configurable list so that one picker offers everything, keeping the separate ones for faces that already use them?

## Checklist

- [ ] Claim is in place (node `nt-watch-stat-complications`); read the complication spec and both complication test files.
- [ ] Get Ollie's answers to the questions above, ideally after he has the Skills complication on a face.
- [ ] Add the new choices to `WatchSkillComplicationChoice` without touching existing raw values; extend the stored-identifier test.
- [ ] Route Power, Energy and Kinetics to their existing readers; add the Hitpoints data path (schema 3 or a scoped read) with tests.
- [ ] Draw the new stats in `WatchSkillComplicationView` with the resource island's art, for every family.
- [ ] Update the Watch Settings guide text.
- [ ] Run `./scripts/test.sh`; capture the face editor and a face with several stats; add the release-log line.
- [ ] TestFlight build and a Watch install; update the canvas.
- [ ] Release roadmap node `nt-watch-stat-complications` (`branch`, `merged`, `live`).


## Current-base draft checkpoint, 15 October 2026

The owner explicitly deferred further physical-device checks while other PRs continue. The normal current-main integration preserves the new stat picker policy and existing notification/connection/Mixing changes. The generic iPhone and embedded Watch simulator build passed; the focused production-source harness passed 10 tests. See `docs/qa/2026-10-15-watch-draft-integration.json` for the exact build/checkpoint revisions and log hashes. The only app change after that build restores historical release-note byte formatting. No device action or installation was performed for this integration check.

Keep this PR draft. The native face picker after the watchOS 26 recommendation fix, simultaneous choices, preserved routes, live account/resource parity, unknown/stale Hitpoints, tinted and Always On widget-host acceptance still need physical qualification. The earlier installed candidate and colour-sheet evidence do not establish these gates. Welcome artwork remains outside this PR.

## What is left, 22 December 2026

On a Mac: regenerate the Xcode project, build both apps, run the three Watch complication test files, and redraw the sample sheets.

On Ollie's Watch:

1. All 21 choices appear under Stats, Flexibility and Prayer included.
2. A slot placed before the update still shows the same stat.
3. Three different stats on one face match the app.
4. Tinted and Always On faces are readable.
5. A tap opens the right screen.
6. With the iPhone away, the numbers stay, and a clock appears when they are old.
