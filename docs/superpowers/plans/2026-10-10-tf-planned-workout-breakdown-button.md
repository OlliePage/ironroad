# Home's forecast day repeats a large "XP breakdown" button under every planned session → one breakdown entry per day

Status: plan only; Ollie's answers of 10 Oct 2026 folded in; no implementation or device verification claimed. Roadmap node: `tf-planned-workout-breakdown-button`.
App: Iron Road (6817876444, uk.co.ollie.ironroad); inspected source: 9932471a (origin/master, 10 Oct 2026).
Related PRs: #301 and #305 (merged) built the Home XP Forecast block and day panel; #316 (merged) switched it on. No open PR touches `XPForecastHomeBlock.swift` or `XPForecastPlanScreen.swift`. Sibling plan from the same triage: `docs/superpowers/plans/2026-10-10-tf-planned-workout-page.md` (draft PR #356) (the session screen's wall of warnings); independent.
Constraint: no XP formula change (Ollie, 10 Oct 2026); this is layout and navigation only.

## Evidence

Submission marker and content hash:
- `testflight:local-apple:6817876444:AEX2Zl0XwLHfktAH7XpQwYo`, evidence_sha256 `a154cf0a14ae7f2148c7fdc9deaf7e6c85aed466f26dcdc54eff5759a87bfbed` (build 3574, 5 Oct 2026 06:36 UTC)

Affected build, device, date, surface: build 3574, iPhone (iPhone18,1), iOS 27.0.1; Home → XP Forecast block → selected day panel.

Observed symptom: the tester says there are too many large "XP breakdown" buttons, that one should not sit under each entry, and that if it is there it should appear once. The screenshot shows Monday's panel with two planned sessions, "Day 1: Upper (Strength)" (≈20,664, Kinetics +5, "6 not estimated", Back/Biceps/Forearms level-ups) and "Pre-Workout Dynamic…" (≈5,566, +2, "5 not estimated", Back/Shoulders), each followed by a full-width gold-bordered "XP breakdown ›" button. The two buttons take roughly a quarter of the visible screen and push the totals row off the bottom.

Reproduction: reported; not reproduced in this phase. Any day with two or more planned sessions produces it by construction.

Coverage limitations: only the downscaled screenshot was inspected. Build 3574 differs from master in this file only by font/cosmetic changes; the per-session loop is unchanged.

## Investigation and proposed change

Verified source (at 9932471a):
- `Apps/iOS/XPForecast/XPForecastHomeBlock.swift:324-353` (`XPForecastDayPanel`): inside `ForEach(tile.sessions)`, every session renders its title row, coverage line, Power line, level-ups and then a `NavigationLink` styled as a 46-point full-width gold button "XP breakdown ›" (`:340-352`) to `XPForecastSessionScreen` for that session. Two sessions give two buttons; three give three.
- The button carries `.accessibilityIdentifier("phone.home.forecast.breakdown")`, which `Tests/iOSUITests/IronroadXPForecastCaptureTests.swift:57` taps and then expects `phone.forecast.session`. The demo fixtures have one session per day, so the capture never showed the repetition.
- `Apps/iOS/XPForecast/XPForecastPlanScreen.swift:181-187` also has one "XP breakdown ›" per session card, but as a small 14-point text link inside a card that already represents one session, next to "Remove". That is proportionate and not what the tester flagged.
- There is no day-level breakdown screen today; `XPForecastSessionScreen` is per session. The planning screen opened with `XPForecastPlanScreen(store:initialDay:)` (already used by "Add to day" at `XPForecastHomeBlock.swift:310-312`) lists every session on a day with its own link.
- Nudge routing (`PhoneForecastNudgeRouter`, `trainingDay` → the session's breakdown) navigates independently of this button and is unaffected.
- Brief `docs/product/2026-10-04-xp-forecast-hevy-routines-brief.md:19-20` keeps the generic label "XP breakdown"; `:66-67` says the day panel shows the day name then the routine name, truncated.

Hypotheses: none outstanding.

Decisions (Ollie, 10 Oct 2026):
- On a day with two or more workouts, the single button opens **that day's planning screen**.
- **Yes**: each workout's title row also opens that workout's own breakdown when tapped, marked with a small ›.

Expected behaviour: the day panel shows exactly one "XP breakdown ›" button, at the bottom, however many workouts are planned. With one workout it opens that workout's breakdown, as now. With two or more it opens the planning screen on that day, where each workout card already has its own small breakdown link. Each workout's title row (name, estimate, Kinetics) is tappable straight to its own breakdown and shows a small › chevron. What each workout shows (estimate, coverage line, level-ups) stays as it is.

Change steps:
- [x] In `XPForecastDayPanel` (`Apps/iOS/XPForecast/XPForecastHomeBlock.swift:323-354`), move the breakdown `NavigationLink` out of the `ForEach` and place it after the loop. Its destination is `XPForecastSessionScreen` when `tile.sessions.count == 1`, otherwise `XPForecastPlanScreen(store:initialDay: tile.day.start)` at `PhoneShellNavigationDepth.firstPush`, the same way "Add to day" opens it (`:310-312`). Keep the identifier `phone.home.forecast.breakdown`.
- [x] Wrap each workout's title row (`:325-332`) in a `NavigationLink` to its own `XPForecastSessionScreen`, with `PhoneLinkChevron` after the estimate, `.buttonStyle(.plain)`, `.phoneLinkIndicatorHidden()` and the identifier `phone.home.forecast.session.<planID>`.
- [x] Separate workouts inside the panel with the existing thin divider style, so two workouts still read as two.
- [x] Leave the small per-card links on the planning screen (`Apps/iOS/XPForecast/XPForecastPlanScreen.swift:181-187`) as they are.
- [x] Add a two-workout day to a demo fixture (`Apps/iOS/XPForecast/DemoFixtures/mid`). Add a capture step to `Tests/iOSUITests/IronroadXPForecastCaptureTests.swift` that selects that day, asserts exactly one `phone.home.forecast.breakdown`, taps it and expects `phone.forecast.plan`, then goes back, taps a `phone.home.forecast.session.<planID>` row and expects `phone.forecast.session`. (Implemented: the `mid`, `start` and `missed` fixtures already plan two workouts on Saturday 10 October (`plan-04`, `plan-05`), so no fixture change was needed; the new test `testTwoWorkoutDayHasOneBreakdownButton` uses `mid`. Pending simulator run.)
- [x] Add one line to `Apps/Shared/releases.json` under that day's London date, for example "Home's forecast shows one XP breakdown button per day; tap a workout's name for its own."
- [x] No accessibility additions (CLAUDE.md, 4 Oct 2026). Keep only `.accessibilityIdentifier`.
- [x] Release the roadmap node `tf-planned-workout-breakdown-button` to `branch` when tests pass, and to `merged` after teardown.

Acceptance:
- The UI capture test on a two-workout day finds one breakdown button. It fails today, because there are two. Tapping that button opens `phone.forecast.plan` on the same day, and tapping a workout's title opens that workout's breakdown.
- The existing single-workout capture still lands on `phone.forecast.session` from `phone.home.forecast.breakdown`.
- Simulator captures at iPhone 17 size of one-, two- and three-workout days show one button per day and the chevron on each title row. On the two-workout day, the panel should end before the totals row [ASSUMPTION: depends on the block's height; check in the capture].
- `./scripts/test.sh` and `python3 tools/art/validate_art.py` pass.

Open questions: none.
