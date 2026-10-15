# Energy that tells one story on every screen

**Status:** Not built. Brief written 5 October 2026 so this is picked up in due course. This draft PR is its tracking home: build it on this branch (roadmap node `sh-energy-truth`), tick the checklist, then mark the PR ready.

## Summary

Energy is the recovery reserve that scales the XP a workout pays. Today the Home Energy card and the receipt of the latest workout can disagree about it, the card prints a raw routine title from the Hevy app (the workout logger that feeds Ironroad), the equipment screen only knows about one barbell, the receipt note is too small to read, and the strength-standards screen says "No assessed lift yet" without saying that dumbbell sets do not count. This brief is audit card PC7 (the plan's seventh punchcard, one root-cause fix with a guard and proof captures) minus the part draft PR #318 has already done: #318 makes the Energy forecast follow the server's real XP policy (finding F05) and switches the Energy multiplier on in production. What remains is making every Energy surface read from one source of truth, so the player never sees two stories. It waits for #318 to land; the server half also needs a Fly deploy.

## What the player sees today

All captures are in `design/reviews/2026-10-03-app-audit/before/`. The canvas is https://claude.ai/artifact/A5914tKZUcovcV7TP3HPES; the relevant artboards are "Home, top and scrolled", "Equipment", "the Log receipt" and "Strength standards".

- **F15**, "Energy card says 'Exhausted 0.25x' while the workout below says 'Energy unavailable, base XP'." Capture `14-home-scrolled.jpg` (and `13-home.jpg` for the card). The card forecasts from the Energy balance alone; the latest-workout panel on Home reads the stored outcome of that one workout. In the capture the balance is 0 of 100, the card says "EXHAUSTED · 0.25× XP", and the workout below it says "ENERGY UNAVAILABLE · BASE XP" with "Recovery evidence was incomplete, so no bonus or reduction was applied."
- **F16**, "Raw Hevy routine title in the Energy card." Capture `13-home.jpg`: "+0 after Reintro - Full Body A (4 to 6 weeks)".
- **F36**, "Skill XP boosts hard-coded to the barbell; rows below the fold." Capture `23-equipment.jpg`: only Chest and Back rows of the boost list are visible under the worn-equipment figure; the rest (15 skills in two columns) are off the bottom of the panel.
- **F42**, "Energy note is 8pt and repeats the Energy contradiction." Capture `25-log.jpg`: the receipt's headline and explanation are set at 8pt.
- **F48**, "'No assessed lift yet' without saying dumbbell sets don't count." Capture `19-challenges-scrolled.jpg`: the sample player did 60 bench sessions with dumbbells and the standards screen still says it has no assessed lift.

What is already fixed by #318 and must not be redone: F05, "Card promises 1.10x XP while the server pays 1.00x." On #318's branch (`origin/claude/sh-first-run-truth-core`), `RecoveryEnergyXPTier.nextWorkoutHeadline(policy:)` takes the newest stored workout's finalisation policy (`Apps/Shared/RecoveryEnergyPresentation.swift`), `EnergyExplainer.howItWorks(policy:)` words the "How Energy works" paragraph to match, and `PhoneHomeScreen.latestEnergyPolicy` finds that policy. Its spec is on `origin/claude/sh-first-run-truth` (PR #283), `docs/superpowers/specs/2026-10-03-first-run-and-truth-design.md` section 4 and plan Task 6.

## Ollie's decisions

- 4 October 2026, on #283: the Energy multiplier is switched on in production. `fly.toml` on #318 sets `WORKOUT_XP_FINALIZATION_POLICY = "energyEvidence"`; it takes effect at the next Fly deploy. Under it each new workout waits for the iPhone's Energy reading, or for a 24-hour deadline that pays 1.00 times, then pays 1.10, 0.75 or 0.25 times by tier (`docs/operations/production-runbook.md`, the paragraph added by #318).
- No other ruling is recorded for these five findings.

## What to build

The whole card in one sentence: every surface that talks about Energy XP renders from one function fed by what the server actually did, and the app stops writing multipliers or reasons of its own.

**Part 1: one outcome story (F15, F42).**

- Two things disagree today. First, legacy rows: migration `v33-workout-xp-policy` added `finalization_policy` to `recovery_energy_xp_outcome` with `DEFAULT 'energyEvidence'` (`Sources/IronroadPersistence/Database.swift:1546`), so every workout stored before that migration reads as an Energy-evidence workout whose evidence never arrived, which renders as "ENERGY UNAVAILABLE · BASE XP". Second, after the production switch, a workout whose Energy reading never arrives within 24 hours legitimately settles at 1.00 times with status `neutralUnavailable`; the card then forecasts 0.25 times beside it.
- #318's forecast takes the policy of the newest stored workout, which for a legacy row is the misleading default. So the forecast can still contradict the receipt for any player whose newest workout predates the migration.
- Root fix, as in plan card PC7: the server publishes its current finalisation policy and multiplier table (the reference branch did this on `GET /workouts`, with the type `WorkoutXPPolicyPayload` in `Sources/IronroadCore/WorkoutXPPolicy.swift`, a table `published(policy:)` built from the same rules the server scores with, an `isValid` check that treats a malformed table as absent, and an older-server fallback to the stored workout's policy), and every Energy surface renders from it. Legacy `energyEvidence` rows that have no real evidence are normalised once, in a one-off migration, to the neutral outcome they actually received, so they stop reading "unavailable" [ASSUMPTION: normalising rows is acceptable to Ollie as long as XP is never rewritten; the reference branch left stored XP untouched, and the builder must confirm that on current master with a test].
- One shared outcome-copy function replaces the separate strings in `RecoveryEnergyXPOutcomePayload.headline`/`explanation` (`Apps/Shared/RecoveryEnergyPresentation.swift:96-147`) and the Home and Log call sites (`Apps/iOS/PhoneHomeScreen.swift:602-612`; `Apps/iOS/PhoneAdventureLogScreen.swift:836-895`). Remove the developer word "evidence" from player copy ("Recovery evidence was incomplete"); `Tests/IronroadCoreTests/PlayerCopyDeveloperWordScanTests.swift` is the existing scan to extend. Whether to say anything when a reading never arrived (1.00 times after 24 hours) is wording for Ollie's voice: say plainly that the workout was paid at full XP because Energy was not read in time.
- F42: set the receipt headline and explanation at a readable size (10 to 11pt, as the reference branch did) and in the house font. The 8pt lines are at `PhoneAdventureLogScreen.swift:887-891` and Home's at `PhoneHomeScreen.swift:609-612` (8pt headline) and `:614` (9pt explanation).
- Reference: `Tests/IronroadCoreTests/EnergyCopyTruthTests.swift` and `Sources/IronroadCore/WorkoutXPPolicy.swift` on closed PR #286 (`origin/claude/eloquent-mccarthy-pzms2x`). The comparison file `/Users/olliepage/Developer/ironroad/.claude/state/audit-branch-comparison.md` judged the server-published table a strong root fix that needs a Fly deploy, but noted its copy reintroduces "evidence" (`WorkoutXPPolicy.swift:289`) and a private `NumberFormatter` (`:307`), which is another XP formatter the XP scans miss; use `XPFormat.whole` (`Sources/IronroadCore/XPFormat.swift`) instead. #286 predates #318, so do not port its forecast code over #318's; take the published table and the outcome function only.

**Part 2: a readable title (F16).**

Add a derived display title for a workout and use it on every Energy surface. The reference branch's `WorkoutDisplayTitle.make` (`Sources/IronroadCore/WorkoutDisplayTitle.swift` there) drops bracketed qualifiers and keeps the last part after " - ", so "Reintro - Full Body A (4 to 6 weeks)" becomes "Full Body A". Use it in `PhoneEnergyCard.changeText` (`Apps/iOS/PhoneEnergyCard.swift:101-112`, which prints `entry.title`), and decide with Ollie whether Home's latest-workout title and the Log rows should use it too (open question). The raw title is set at the server in `Sources/IronroadServer/ScoringWorkoutProcessor.swift:831-834` and stored as the Energy debit's title; do not rewrite stored titles, derive at display.

**Part 3: boost rows from the catalogue (F36).**

`PhoneEquipmentSkillBonusGrid` (`Apps/iOS/PhoneEquipmentScreen.swift:572-628`) takes `hasIronboundBarbell` and shows 5 percent only for `skill == .chest`. Replace it with rows built from the equipped items' `xpBoosts` (`EquipmentItemDefinition.xpBoosts`, `Sources/IronroadCore/Equipment.swift:47`, each an `EquipmentXPBoost` with a skill, an `exerciseTag` and a multiplier; the catalogue has one item today, the barbell, boosting Chest by 5 percent on barbell exercises). The rows should name the exercise tag where it limits the boost ("Chest +5% on barbell lifts"), list skills that have a boost first, and be reachable without scrolling past the paper-doll figure: with nothing equipped today every row is a dash and only two are visible. The reference branch did the first part in `EquipmentBoostSummaryTests`; the comparison file calls it good. Coordinate with `it-wear-armour` and `it-catalogue-drops-and-art`, which will add many more items and slots to this same screen, and with `sh-shell-floating-bar`, which changes the room the bottom of this panel has.

**Part 4: say why dumbbell sets don't count (F48).**

The standards matcher accepts barbell lifts only (`StrengthStandardsRegistry`, `Sources/IronroadCore/StrengthStandards.swift:154-215`, and `templateIDs(for:templates:)` at `:296-313`); the status copy `case .noEvidence: "No assessed lift yet"` (`Apps/iOS/PhoneStrengthStandardsStore.swift:104`) is the one message for both "nothing logged" and "nothing counted". Root fix from plan card PC7: the server's standards payload carries a count of sets that were left out and the reason (the reference branch added `excludedSetCount` and `exclusionReason` to `StrengthStandardPayload`, both optional so an older server still decodes, with `exclusionText` and `noAssessedLiftText` in `Sources/IronroadCore/StrengthStandardsPayloads.swift`, giving "N sets on dumbbells, machines or cables don't count: this standard needs a barbell.").

**Important ordering dependency.** Card PC6 (`sh-detail-screens`, a sibling brief) folds the five strength standards into the Barbell and Calisthenics diaries and deletes the standalone screen that F48's copy lives on. If PC6 lands first, F48's explanation belongs on the diary tasks' progress text, built from the same near-miss count, in `Sources/IronroadCore/Diaries/DiaryJudge.swift` (its progress strings such as "best N of M × body mass" are around `:340-390`). If this card lands first, put the copy on the current screen and expect `sh-detail-screens` to move it. The builder must check which has merged before starting this part.

## Out of scope

- Fragment names, the Watch complication work, and any change to the Energy formula, tier thresholds or the multipliers themselves (decided; only their presentation is in scope).
- Rewriting any stored XP or Energy balance. Normalising legacy outcome rows' labels must never change XP.
- The Energy card's layout and the Sleep recovery settings.
- Making the floating resource bar show Energy differently (that is `sh-shell-floating-bar`).
- Any accessibility work: no VoiceOver labels or larger-text layouts (CLAUDE.md); keep `.accessibilityIdentifier`.

## Depends on and blocks

- Depends on `sh-first-run-truth-core` (draft PR #318): it provides the policy-following forecast, `EnergyExplainer`, and the production switch. Rebase onto it after it merges.
- Depends on `sh-audit-punchcards` (merged).
- Coordinates with `sh-detail-screens` (where the strength standards go) and `it-catalogue-drops-and-art` / `it-wear-armour` (more items on the equipment screen).
- Needs a Fly server deploy for the published policy and the standards exclusion fields (`docs/operations/production-runbook.md`; releasing from the M5 Mac is a manual step Ollie starts himself).
- Blocks `qa-audit-closeout` for F15, F16, F36, F42 and F48.

## References

- Register: `docs/product/2026-10-03-app-audit-register.json` (F05, F15, F16, F36, F42, F48; root R7). Plan card PC7, "The server's facts drive the copy": `docs/superpowers/plans/2026-10-03-app-audit-punchcards.md`. Its guard: with a neutral policy no Energy surface renders any multiplier other than 1.00 at any balance from 0 to 100; no outcome copy contains "unavailable" or "evidence" under a neutral policy; no Energy string contains a fixture's raw routine title; every `xpBoosts` entry produces a non-dash row; a dumbbell-bench fixture produces exclusion copy.
- #283 and #318: `docs/superpowers/specs/2026-10-03-first-run-and-truth-design.md`, `docs/superpowers/plans/2026-10-03-first-run-and-truth.md` on `origin/claude/sh-first-run-truth`; code on `origin/claude/sh-first-run-truth-core`.
- Captures: `design/reviews/2026-10-03-app-audit/before/13-home.jpg`, `14-home-scrolled.jpg`, `23-equipment.jpg`, `25-log.jpg`, `19-challenges-scrolled.jpg`; runbook `design/reviews/2026-10-03-app-audit/capture-runbook.md`.
- Canvas boards: `Home.dc.html`, `Equipment.dc.html`, `Log.dc.html`, `Standards.dc.html` (local copies named in the shared writer context).
- Energy design: `docs/product/2026-09-02-energy-and-sleep-recovery.md`, `docs/operations/production-runbook.md` (Energy XP policy section).
- Reference implementation: closed PR #286, `origin/claude/eloquent-mccarthy-pzms2x`: `Sources/IronroadCore/WorkoutXPPolicy.swift`, `WorkoutDisplayTitle.swift`, `StrengthStandardsPayloads.swift`, `Apps/Shared/ServerWorld.swift`, `Tests/IronroadCoreTests/EnergyCopyTruthTests.swift`; comparison `/Users/olliepage/Developer/ironroad/.claude/state/audit-branch-comparison.md` rows F05, F15, F16, F36, F42, F48.
- Existing tests to extend: `Tests/IronroadCoreTests/RecoveryEnergyXPTests.swift`, `RecoveryEnergyPayloadTests.swift`, `PlayerCopyDeveloperWordScanTests.swift`, `Tests/IronroadCoreTests/StrengthStandardsTests.swift`, `AppsTests/iOS/PhoneStrengthStandardsPresentationTests.swift`.
- Repository rules: `CLAUDE.md` (no accessibility work, release log) and `HANDOVER.md`.

## Acceptance and proof

- On Home, with any Energy balance from 0 to 100, the card's forecast and the latest workout's outcome never contradict each other. A workout stored before the migration reads as an ordinary full-XP workout, not "unavailable".
- The Energy card names the workout by a short title ("Full Body A"), never "Reintro - Full Body A (4 to 6 weeks)".
- The equipment screen's boost list is built from the equipped items' boosts, shows its rows without scrolling past the figure, and shows no dash for a skill that has a boost.
- The receipt's Energy note is at least 10pt in the house font and uses no developer word.
- A player with only dumbbell bench sets is told why no lift counts. [Wherever the standards then live; see the dependency note.]
- Guards, each failing if the problem returns: a test that for a neutral policy every balance from 0 to 100 yields 1.00 and no tier headline; a test that no outcome copy contains "unavailable" or "evidence" under a neutral policy; a test that no Energy string contains a fixture's raw routine title; a test that every `xpBoosts` entry produces a non-dash row; a dumbbell-bench fixture producing exclusion copy; a migration test that legacy rows are relabelled and total XP is unchanged.
- After captures, saved to `design/reviews/2026-10-03-app-audit/after/PC7/` using the capture runbook: Home, scrolled Home, the Log receipt, Equipment, and the strength standards or diary task.
- Release-log line for `Apps/Shared/releases.json`: "Your Energy forecast and your workout receipts now tell the same story."

## Open questions for Ollie

- When a workout's Energy reading never arrived within 24 hours and it was paid at full XP, what should the receipt say? The builder will propose one plain sentence for him to approve before it ships.
- Should the short workout title ("Full Body A") also replace the raw title on Home's latest-workout panel and in the Log rows, or only on the Energy card? This brief assumes the Energy card only, because a Log row is a record of what Hevy called the workout.

## Checklist

- [ ] Claim the node (`python3 tools/roadmap/claim.py sh-energy-truth "..."`); confirm #318's state and rebase onto it; check whether `sh-detail-screens` has merged.
- [ ] Add the server-published policy and multiplier table, the app-side reading of it and the older-server fallback, with tests; one-off migration for legacy outcome rows (XP untouched).
- [ ] Replace the Energy headline and explanation strings with one shared outcome-copy function; remove "evidence" from player copy; raise the receipt note to a readable size.
- [ ] Add the derived workout title and use it on the Energy card.
- [ ] Build the equipment boost rows from `xpBoosts`; bring them into view; tests per entry.
- [ ] Add the exclusion count and reason to the standards payload (or the diary task text, per the dependency note) and show the reason.
- [ ] Update the register statuses and guard names for F15, F16, F36, F42, F48; deploy the server (Ollie starts the release himself).
- [ ] Take the after captures into `design/reviews/2026-10-03-app-audit/after/PC7/`.
- [ ] Add the release-log line, ship a TestFlight build, update the audit canvas, release the roadmap node.
