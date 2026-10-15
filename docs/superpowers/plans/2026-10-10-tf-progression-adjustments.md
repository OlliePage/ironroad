# Unexplained "Progression adjustment" lines on Log workout rows: hide them, keep them only deep in the workout detail

Status: implemented on branch; simulator-verified on iPhone 17 Pro, iOS 27.0; no device check yet.
App: Iron Road (6817876444, uk.co.ollie.ironroad); inspected source: 628e3b71 (origin/master, 10 Oct 2026).
Roadmap node: `tf-progression-adjustments` (area shell, feeds `go-prod-ready`).

Related PRs:
- #343 and #346 (merged 6 Oct) added Energy corrections, protected history and the adjustment ledger these lines come from.
- #349 (merged 6 Oct) preserved workout calculations and added the DataGrip analyst package, which is the read-only way to confirm the trigger below.
- #364 (open draft) adds the shared fold component `PhoneFoldSection` (Home's XP Forecast look). This branch does not stack on it. It uses what is on master, and switches to `PhoneFoldSection` once #364 merges.

## Evidence

Submission marker and content hash:
- `testflight:local-apple:6817876444:AG9RhTRcMg316209j-nu9Hc` evidence_sha256 `a529c18f94467c00ab6ecb9f0b85723185bc350e0eee6715bbc8f4e026d3268b`

Affected build, device, date, surface: build 3582, iPhone on iOS 27.0.1, reported 10 Oct 2026 13:24 UK; an Adventure Log workout row.

Observed symptom: Ollie says he never approved this copy, does not know what it does or why it is there, and that it repeats over several lines. Screenshot: under the row's "−19 Energy · ×1.00" line are three green lines, "Progression adjustment · +69 XP", "· +700 XP" and "· +14 XP", each dated "10 Oct 2026 at 7:58", above the row's BACK and FOREARMS skill tiles.

Reproduction: reported only; the lines are reproduced with fixture data in the "before" captures (local run dir `captures/tf-progression-adjustments/before-*.png`).

## Investigation

What the lines are (verified in source at 628e3b71):
- Every server replay of the workout stream (`performReplay`, `Sources/IronroadPersistence/SQLiteProjectionStore.swift`, and the nightly decay evaluation, `SQLiteProjectedDecay.swift:32`) ends with `reconcileProtectedEnergyHistory(operation: .projection(...))` (`SQLiteEnergyHistoryAccounting.swift:250-310`). That compares each past award's current XP per skill with what history had already accounted for. Any difference is written to `energy_history_adjustment` as a "projection" row dated at the moment of the replay, not the workout.
- The workout list and detail read those rows grouped by operation (`readHistoricalWorkoutAdjustments`, `SQLiteEnergyHistoryReaders.swift:110-126`), so each separate replay run that changed this workout becomes its own line. Three lines at 07:58 means three replay runs in the same minute that each raised this workout's XP.
- The phone prints them in `PhoneWorkoutHistoryChanges` (`Apps/iOS/PhoneAdventureLogScreen.swift:2146-2161`). That view is used on every Log row (`:509`) and on the workout detail (`:640`). The copy is registered in `Apps/Shared/RecoveryEnergyPresentation.swift:383`. "Award adjustment" and "Decay adjustment" lines come from the same view.
- The same adjustments also appear in the skill page's XP history (`SQLiteEnergyHistoryLedger.swift:120-140`). That surface is out of scope here.

Trigger (read-only reasoning; no production access):
- No server code changed in the window. There are no `Sources/` commits between 9 Oct 12:00 and 10 Oct 09:00, and deploys are manual, so a deploy-time rescore is unlikely.
- Not the nightly decay sweep, which runs around 03:00 UTC, not 06:58 UTC. Not `rescore`, which is a manual CLI command (`Sources/ironroad-server/Entrypoint.swift:154`). Not Energy checks, which are written as "energyCheck" rows and filtered out of these lines.
- The candidates are the replays that new inputs start. All of them can re-price a workout that happened after the input's own time:
  - a Hevy import or edit (`.hevyImport`, `.hevyEdit`);
  - an Apple Health weigh-in (`.weighIn`, anchored at the reading's measured time, `SQLiteBodyMassStore.swift:112`). The phone sends these when the app syncs, and a 14-day lookback can backdate them (`Apps/iOS/BodyMassHealthSyncStore.swift`);
  - a Health activity or derived award, or its settlement 6 hours later (`.derivedAward`, `.activitySettlement`).
- The most likely trigger is the phone's Health sync when the app opened at about 07:58. A weigh-in measured before this workout changes the seven-day body-mass average the workout is priced with. A lower average raises the absolute-strength term, so XP goes up. That fits a Back/Forearms strength session gaining XP, and one line per reading. A Hevy edit of the same workout at 07:58 would look the same.
- **Confirmed by Ollie (10 Oct 2026):** the 07:58 recalculation followed him approving the Apple Health connection that morning. Historical Health data arrived and past workouts were rescored, so the +783 XP is legitimate. No further investigation is needed.

## Ollie's decision (10 Oct 2026)

Hide the adjustment lines (progression, award and decay) from the Log workout rows. Keep them only inside the deepest fold of the Log workout detail, so they are never visible without opening folds. Energy-check lines are not part of this decision and stay as they are.

Follow-up answers (10 Oct 2026):
- A1: at the bottom of the Log workout detail, add a closed "WORKOUT DETAILS" fold matching the result screen. Inside it goes a closed "XP ADJUSTMENTS" fold holding the adjustment lines. They are two folds deep and never visible unless both are opened. Both use the shared `PhoneFoldSection` from #364.
- A2: each skill page's XP history does the same. Adjustment entries leave the list and sit inside a closed "XP ADJUSTMENTS" fold.
- A3: the trigger is confirmed (see Investigation).

## Change steps

- [x] 1. Log rows: stop passing `historyAdjustments` to `PhoneWorkoutHistoryChanges` on the row (`PhoneAdventureLogScreen.swift:509`); energy-check lines stay.
- [x] 2. Log workout detail: remove the adjustment lines from the always-visible block (`:640`). Add a closed "WORKOUT DETAILS" `PhoneFoldSection` at the bottom of the page, with a closed "XP ADJUSTMENTS" `PhoneFoldSection` inside it. Only add them when the workout has adjustments.
- [x] 3. Skill XP history (`PhoneSkillXPLedgerScreen.ledgerContent`, `Apps/iOS/PhoneSkillDetailScreen.swift`): leave Progression/Award/Decay adjustment entries out of the list, and show them in a closed "XP ADJUSTMENTS" fold after it. Add a request injection to the ledger view model so it can be tested.
- [x] 4. Tests that fail first: the Log detail shows no adjustment text with its folds closed and shows it with both opened; the skill page shows no adjustment text in its history list.
- [x] 5. Release note line in `Apps/Shared/releases.json`.
- [x] 6. No accessibility additions (repo rule of 4 Oct 2026).

## Acceptance

- [x] Log row with progression, award and decay adjustments: no "adjustment" text on the row (`testLogRowShowsNoHistoryAdjustmentLines`, failed first, passes on iPhone 17 Pro).
- [x] Log workout detail: no adjustment text until both folds are opened; opening them shows each line.
- [x] Skill page XP history: no adjustment entries in the list; they appear inside the closed fold.
- [x] `./scripts/test.sh` passes; Log presentation suites pass on iPhone 17 Pro, iOS 27.0.
- [x] Before and after captures on iPhone 17 Pro: Log row, Log detail with folds closed and both open, a skill page.

## Open questions

None. A1 to A3 are settled above.
