# Level-up notification feedback — verification, 14 September 2026

The [product amendment](../../../docs/product/2026-09-14-level-up-notification-feedback.md)
records Ollie's four items: no aggregate "levels gained" push or card, no paged
black level-up dialog, and a Fitness (combat) level congratulations through the
same per-subject pipeline. Branch `claude/beautiful-babbage-uljkgn`, PR #92,
roadmap node `nt-level-up-feedback`. The branch was written in a remote session
without a compiler; this record is the first run of every gate. It is review
evidence on the branch, not a deployment: the server (v38) is not on Fly and
neither app is installed on a physical device.

## What the gates found and fixed

| Gate | First run | Repair |
| --- | --- | --- |
| `./scripts/test.sh` | Two compile errors, then a crash that ended the run with no summary | A correction-store test still read `.skill`; the v38 rebuild test asserted inside a database closure; the ledger expectation lacked v38; chest 30 + back 17 now lift Fitness 1 → 2, so a third notice emptied a two-item delivery ID list. The ordering test now pins Fitness last. |
| iOS and Watch compile | "unable to type-check this expression in reasonable time" in `IronroadWatchApp.swift` | A `#if DEBUG` proof screen still built a Watch gain with `skill:`; the solver reported it elsewhere in the body. |
| iOS presentation tests | Three receipt tests expected the removed dialog copy or the removed aggregate body | Expectations moved to the level tiles and the complete receipt; the reveal-reset test now uses a no-level second result, since a raised-level receipt opens complete. |

Nothing was skipped, disabled or quarantined. The runbook ledger lists v38 and
moves the unstarted F1 range to v39.

## Automated evidence

| Check | Result |
| --- | --- |
| `./scripts/test.sh`, macOS (Core, Persistence, Server, APNs, QA) | 2,110 tests / 242 suites passed (after the repairs; the first run stopped on two compile errors, the third on a fatal error) |
| iOS native unit tests (XCTest + Swift Testing), iPhone 17, iOS 26.5 | 78 XCTest cases passed (three new Fitness renders included) and 299 Swift Testing tests / 40 suites passed |
| iOS UI tests, same simulator | 36 executed, 5 skipped (the fight and outcome acceptance cases wait for their configured rigs), 0 failures |
| Watch native tests, Apple Watch Series 11 (46mm), watchOS 26.5 | 92 tests / 8 suites passed (one new Fitness render test) |
| Release compile gates (`generic/platform=iOS`, `generic/platform=watchOS`) | both `BUILD SUCCEEDED` |
| `scripts/regenerate-project.sh` | byte-identical to the committed project (the hand edit was correct) |
| Linux image | `docker build` of the branch `Dockerfile` succeeded (Swift 6.2.4 jammy, pinned digests) |
| `v38-fitness-level-notices` rehearsal on Linux SQLite 3.37.2 | see below |
| QA rig, disposable server at v38 | `full-body-a` replay produced nine skill notices then `fitness` 4, identity `<event>.level.fitness`; `HeadlineNumbers.fitnessLevel` agrees |
| Real-workout phone acceptance (`tools/qa/check_workout_phone.py`) | passed once the runner was retargeted at the grouped Settings: 1 executed, 0 failed, real HTTPS, `full-body-a` scored 15 → 151, final unseen count 0 |

### v38 rehearsal

The container run used the checksum-verified stable copy of the serving
Machine's database taken on 13 September (receipt beside it on this Mac; SHA-256
`e9a0e423…`), consolidated with `verify-sqlite-backup.sh`, seeded into a Docker
volume owned by the image's unprivileged user and opened by the branch's
`ironroad-server` with `--network none`, `PUSH_ENABLED=false` and discovery off.
[v38-rehearsal-receipt.json](v38-rehearsal-receipt.json) records it:

- v38 applied as the 32nd migration; clean shutdown, exit 0.
- 22 notices, 26 level-up deliveries and 2 aggregate deliveries byte-identical
  before and after; `xp_event` 19 rows with an unchanged sum; 157 schema
  objects with the same names and types.
- The notice subject CHECK now lists the fifteen skills and `fitness`; the
  delivery foreign key still names `workout_level_up_notice`; the insert
  trigger is recreated.
- `PRAGMA integrity_check` ok, `PRAGMA foreign_key_check` empty; a second boot
  leaves the ledger at 32 and the notices identical.

The 14 September workout is not in that copy (it postdates it), so the
rehearsal covers the same table shapes production has today but not that
day's rows. The pre-deploy snapshot and rehearsal in
`docs/operations/production-runbook.md` §2–3 remain the deployment's own gate.

## Captures

Native simulator renders from the hosted presentation tests (drawn by the real
views inside the test host window) and `xcrun simctl` screenshots of the QA
simulator. No design mock-ups.

| Receipt with the Fitness tile | Banner 1 of 2: Chest | Banner 2 of 2: Fitness |
| --- | --- | --- |
| ![Receipt](receipt-fitness-tile.png) | ![Chest banner](banner-1-chest.png) | ![Fitness banner](banner-2-fitness.png) |

| Tray row naming every final level | Content extension, Fitness push | In-app fallback banner from a Fitness push |
| --- | --- | --- |
| ![Tray](tray-row-fitness.png) | ![Expanded notification](expanded-notification-fitness.png) | ![In-app banner](phone-fitness-push-in-app-banner.png) |

The in-app banner is a real `simctl push` of a Fitness level-up to the QA
simulator while the app was in front: the service and content extensions are
bypassed in that state, so the app's own fallback drew the weapon art. The same
push with the app closed showed nothing, because the fresh simulator had never
granted notification permission; the content-extension render above is the
real `LevelUpNotificationContentController` displaying the Fitness payload, and
the thumbnail test proves every subject, Fitness included, produces a bounded
attachment through the service extension's maker.

| Watch card, Fitness | Watch notification, Fitness | Watch card, Chest (unchanged) |
| --- | --- | --- |
| ![Watch Fitness card](watch-card-fitness.png) | ![Watch Fitness notification](watch-notification-fitness.png) | ![Watch chest card](watch-card-chest.png) |

Watch images are `ImageRenderer` exports of `WatchLevelUpDialog` and
`WatchLevelUpNotificationCard` at the 46 mm width from the Watch test run.

## Real-workout acceptance on the QA simulator

`tools/qa/check_workout_phone.py` drives the ordinary phone UI against a
disposable HTTPS QA server: Settings setup code, the stashed `full-body-a`
webhook, forge, receipt, stored action, weigh-in and deletion correction. The
test in `Tests/iOSUITests/IronroadWorkoutOutcomeAcceptanceTests.swift` now
asserts the receipt follows the forge with no dialog, no Skip, no stored
level-count headline and a `phone.outcome.fitness-level` tile. It passed on
the fifth attempt: the first was killed by a QA teardown in this session, and
the next three found the runner stale against master's grouped Settings
(connection form on its own page, no close button, `Total level: N` footer),
which PR #88 changed after the runner was last run. Those retargetings are in
this branch.

| Receipt after the forge, real workout | First congratulations banner | Next banner after dismissing one |
| --- | --- | --- |
| ![Real receipt](real-workout-receipt-fitness-tile.png) | ![First banner](real-workout-banner-first.png) | ![Next banner](real-workout-banner-next.png) |

The real receipt shows FITNESS LEVEL 1 → 4 beside TOTAL LEVEL 15 → 151 with
the Kinetics reward above and no headline card; the QA rig's database holds
the matching `fitness` 4 notice.


## Not verified here

- No Fly deployment and no `make update`: the server must carry v38 before the
  apps are installed, and both are Ollie's calls.
- No physical push delivery; APNs was not contacted.
- The Watch simulator's system notification was not captured (no permission
  flow without a driver); the Watch renders above are the evidence.
