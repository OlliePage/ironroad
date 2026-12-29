# XP forecast: finishing on a Mac with Xcode (handoff, 4 October 2026)

This is the hand-off for the agent that finishes the XP forecast on Ollie's
Mac. Everything in the brief
(`docs/product/2026-10-04-xp-forecast-hevy-routines-brief.md`) is written and
sits on one branch, `claude/xp-forecast-nudges`, in one pull request against
master. The server, core and persistence code is complete and tested on Linux:
3,570 Swift tests pass on Swift 6.2.4. The iPhone and Watch SwiftUI was
written in a Linux cloud session with no Xcode, so **none of the app code has
been compiled yet**. Your job is to compile it, fix what breaks, capture the
screens against the design canvas and get the pull request ready for Ollie.

Ollie is the customer, not a developer. Do not ask him to run commands or make
technical decisions. When something is ambiguous, pick what best matches the
brief and the canvas, write the choice in the pull request, and keep going.

## What is in the branch

| Layer | Where | State |
|---|---|---|
| Forecast engine, calendar, payloads, wording | `Sources/IronroadCore/XPForecast*.swift` | Tested on Linux |
| Hevy routine and folder reads, routine-to-plan adapter | `Sources/HevyKit/HevyRoutines.swift`, `RoutinePlanAdapter.swift` | Tested on fixtures; never run against a live Hevy account |
| Server API and saved plans (`/forecast`, flag `IRONROAD_XP_FORECAST`) | `Sources/IronroadServer/XPForecastService.swift`, `XPForecastRoutes.swift`, `Sources/IronroadPersistence/SQLiteXPForecastStore.swift` (migration `v66-xp-forecast`) | Tested on Linux |
| Board 8 nudges (flag `IRONROAD_XP_FORECAST_NUDGES`) | `Sources/IronroadCore/XPForecastNudges.swift`, `Sources/IronroadServer/XPForecastNudgeService.swift`, `Sources/IronroadPersistence/SQLiteXPForecastNudgeStore.swift` (migration `v67-xp-forecast-nudges`), APNs `plan_nudge` key | Tested on Linux |
| iPhone screens, boards 1 to 7 | `Apps/iOS/XPForecast/` plus changes to `PhoneHomeScreen.swift`, `PhoneRootScreen.swift` | **Not compiled** |
| iPhone nudge tap and foreground banner | `Apps/iOS/IronroadAppDelegate.swift`, `Apps/Shared/RemoteNotificationRouting.swift`, `Apps/iOS/XPForecast/PhoneForecastNudgeRouter.swift`, `PhoneOutcomeBanner.swift` | **Not compiled**; routing logic unit-tested |
| Watch Today card and nudge tap | `Apps/watchOS/WatchForecastTodayScreen.swift`, `IronroadWatchApp.swift`, `IronroadWatchAppDelegate.swift`, `WatchNotificationCoordinator.swift` | **Not compiled** |
| Capture UI test for boards 1 to 7 | `Tests/iOSUITests/IronroadXPForecastCaptureTests.swift` | **Never run** |
| App unit tests | `AppsTests/iOS/XPForecastPhoneStoreTests.swift`, `AppsTests/Shared/RemoteNotificationRoutingTests.swift` | Pass in a Linux harness that compiles the non-UI app files; never run in Xcode |

`Ironroad.xcodeproj` was regenerated with the pinned XcodeGen 2.46.0 (built
from source on Linux), so it lists every new file. `project.yml` adds the
`Apps/iOS/XPForecast/DemoFixtures` folder as a resource.

## Steps, in order

1. **Storage first.** Follow `CLAUDE.md`: on the SSD machine, verify mount
   UUID `74D12A56-7E2E-3D69-8DC7-16D8FA0AA851` and use the MacOffload paths. On
   the laptop, stay in the repository and set
   `IRONROAD_ROADMAP_SCRATCH_ROOT`. Point Swift scratch and Xcode DerivedData at
   explicit paths either way.
2. **Check out and sync.** `git fetch origin && git checkout claude/xp-forecast-nudges`,
   then merge `origin/master` (roadmap file conflicts: take master's and run
   `python3 tools/roadmap/build_tech_tree.py`). Run
   `scripts/regenerate-project.sh --check`; it must report no drift.
3. **Claim.** The screens node is paused for exactly this step:
   `python3 tools/roadmap/claim.py pr-xp-forecast-screens "Build the forecast screens in Xcode, fix compile errors, capture boards"`,
   commit, run `tools/roadmap/push_roadmap_to_master.sh`, and republish
   `docs/roadmap/tech-tree.html` to the `meta.artifactUrl` preview.
4. **Build both schemes** (`Ironroad` and `IronroadWatch`) for a simulator and
   fix every compile error. Expect some: these files were reviewed by eye only.
   Likely spots are `navigationDestination(item:)` on the Home block (it needs a
   `NavigationStack` ancestor, which Home's panel should provide), the
   `ForEach`/`ViewBuilder` bodies in the plan, routine and session screens, and
   `Color(hex:)`, which was made non-private in `IronroadStyle.swift`. Keep
   fixes minimal and in the same files.
5. **Run the tests.** `./scripts/test.sh`, then the app unit tests
   (`XPForecastPhoneStoreTests`, `RemoteNotificationRoutingTests` and the
   existing suites, which must stay green, including the source scan tests).
6. **Capture boards 1 to 7.** Run
   `xcodebuild test -scheme Ironroad -destination 'platform=iOS Simulator,name=iPhone 16' -only-testing:IronroadUITests/IronroadXPForecastCaptureTests`.
   It launches `--ironroad-ui-smoke --ironroad-demo-world --ironroad-xp-forecast-demo=<new|start|mid|missed>`,
   which serves fixtures the real engine computed, so no server or Hevy key is
   needed. Each screenshot is named after its board. Compare every capture with
   the canvas (https://claude.ai/artifact/7n5zbB6sY8BsK8JX9oWm3k, page "Power
   forecast flow"). The canvas numbers are samples; the layout, wording, order,
   colours and chrome are what must match. The brief's "Screen decisions from
   design review (4 October 2026)" section overrides older parts of the canvas.
   Fix differences and re-capture.
7. **Board 8 on the simulator.** With the demo running, push a sample nudge:
   `xcrun simctl push booted uk.co.ollie.ironroad nudge.apns`, using the payload
   below. Capture the banner, then tap it and capture where it lands. For
   `trainingDay` that should be the session's XP breakdown; for
   `sessionSlipped`, planning that day; for `weekAhead`, Home's forecast on that
   week. For the Watch, run the `IronroadWatch` scheme and push the same payload
   to the Watch simulator (bundle `uk.co.ollie.ironroad.watch`). A tap should
   open the Today card. If a tap cannot be driven from a UI test, add a
   debug-only launch argument that sets `PhoneForecastNudgeRouter.shared.pending`
   (or `WatchNoticePageSelection.shared.receive(.forecastToday)`) and capture from that.
8. **Live Hevy check, if a key is available on the Mac.** Read one page of
   `GET https://api.hevyapp.com/v1/routines` and `/v1/routine_folders`, and
   confirm `HevyRoutineTests` fixtures match the real shape (lenient numbers,
   `rep_range`, folder ids). Adjust the models and fixtures if they differ. If
   there is no key, say so in the pull request; do not ask Ollie for one.
9. **Release and hand back.** Attach the screenshots to the pull request, one
   per board. Release `pr-xp-forecast-screens` to `branch` with the capture
   test as evidence, push the roadmap to master, republish the preview. Leave
   the pull request as a draft. Do not merge it and do not deploy.

Sample `nudge.apns` for step 7 (change `nudge`, `day` and `planID` to try the
others; `plan-01` exists in the `start` demo):

```json
{
  "Simulator Target Bundle": "uk.co.ollie.ironroad",
  "aps": {
    "alert": { "title": "Push A today", "body": "Three skills are ready to level." },
    "category": "IRONROAD_PLAN_NUDGE_V1"
  },
  "schema_version": 1,
  "event_id": "evt_00000000000000000000000000000001",
  "route": "plan_nudge",
  "plan_nudge": { "nudge": "trainingDay", "day": "2026-10-05", "planID": "plan-01" }
}
```

## Rules that still apply

- **No accessibility work** (Ollie, 4 October 2026): no VoiceOver labels,
  values, hints, traits or focus; no Dynamic Type layouts; no Reduce Motion
  variants. Only `.accessibilityIdentifier`, which the UI tests use. The branch
  carries none of the forbidden kinds.
- **No `releases.json` line** while the feature is behind its flags. The pull
  request that switches the flags on adds it.
- **Everything stays off by default.** App: launch argument
  `--ironroad-xp-forecast` or the `ironroad.xpForecastEnabled` default.
  Server: `IRONROAD_XP_FORECAST`, and for nudges also
  `IRONROAD_XP_FORECAST_NUDGES` (pushes need `PUSH_ENABLED`).

## Decisions already taken (do not reopen)

- Planned sessions are scored by appending them to a copy of the replayed
  projection, so the forecast always follows the production scoring rules,
  including scoring v7 (sets scored against the pre-session best).
- Energy is an assumption the phone sends; the server assumes Normal for
  nudges, which cannot see it.
- Nudges ride the existing Level ups notification switch. The preference
  payload rejects a seventh key, so a new switch would break installed phones.
- One day-specific nudge per day. A missed session is told the next morning, a
  Sunday's too ([No soft landings](2026-12-28-no-soft-landings.md), 29 December
  2026; until then one was not told across weeks).
- The Watch Today card opens from a nudge tap only.
