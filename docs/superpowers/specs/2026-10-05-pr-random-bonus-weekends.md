# Bonus weekends that arrive at random, a few times a year

**Status, 15 October 2026:** Implementation authorised and roadmap node `pr-bonus-events` claimed on this branch. The owner has settled the rules below. No implementation or acceptance pass is claimed yet; this PR remains draft until the source and relevant checks are complete.

## Summary

A bonus weekend is a surprise: now and then, with no schedule the player can learn, every workout over a weekend earns half as much XP again (1.5 times), a banner on Home says so, and the workout receipt shows the reason for the extra XP. Today nothing in the app is ever "coming up"; every week looks the same in advance, so there is no moment of excitement. Ollie ruled on 3 October 2026 that the timing must be random, not monthly and not announced on a Friday, and that the banner must look special and be built from the game's own art. Nothing of this exists yet: no weekend rule, no storage, no banner, and the written spec and the roadmap node still describe the older monthly, Friday-announced plan, which this brief replaces.

## What the player sees today

Nothing. No bonus weekend exists in the server, the scoring rules or the app. The only multiplier on a workout's XP that the player ever meets is the Energy multiplier (Fresh legs, Normal, Low Energy, Exhausted), shown on the receipt as the Energy line. Home has the progress card and the Energy card and nothing above them.

The register records the idea as proposal P5, "Bonus weekends fall at random across the year, never on a cadence" (`docs/product/2026-10-03-app-audit-register.json`, concept section, node `pr-bonus-events`), and the rejection R-P5, "Bonus weekends on a fixed cadence, rejected by Ollie, 3 Oct 2026". The canvas artboard is "Any week: a bonus weekend, out of the blue" (https://claude.ai/artifact/A5914tKZUcovcV7TP3HPES). The concept board (`ConceptBonusWeekend.dc.html`, "Not built yet / Designed only") shows one phone, the Home screen titled HOME, with a banner plate across the top and below it the real Home cards, cut from the shipped capture (the "Your progress" card and the Energy card). The banner is a framed plate built from existing art: a stone-step background in the style of the gate, a blue pennant, a bronze frame, and a slow shine moving across it (the board's own words). Its text, top to bottom: a small "IT'S HERE", then "BONUS WEEKEND" as the title, then "Every workout earns half again", then "Ends Sunday at midnight". A badge on the plate reads "1.5×" over "XP". The side notes say the weekend turns up "a handful of times a year and never on a schedule", that during it the workout receipt shows the 1.5× beside the Energy line, that nobody knows when the next one comes, that it is "an invitation with no penalty for missing it", and that multipliers stack as already decided with the event never above 2×.

## Ollie's decisions

- 3 October 2026, canvas comment: "it should be truly random and sprinkled across the year, so the player feels excited when its around. if its on a cadence then it will get boring".
- 3 October 2026, design ruling: bonus weekends are random, never on a cadence. Rewards must look special; "a coloured border is not a design", so the banner uses the game's own art, not a yellow border.
- 3 October 2026, open question left on the canvas: should there be a minimum gap between two bonus weekends? (See Open questions.)
- 6 September 2026, grill decisions 1 and 2 (`docs/product/2026-09-06-grill-session-decisions.md`): session multipliers (Fresh legs, comeback, muscle memory, bonus weekends and gear) all multiply with no cap; the weekend is set at 1.5 times and never above 2 times. The same text analyses "comeback against an announced bonus weekend" reaching 3.3 times; the analysis assumed an announcement, which the 3 October ruling removes.
- Repository rules: no accessibility work; fixed text sizes.

## What to build

### Scope in plain language

1. A server rule decides, deterministically, whether a given weekend is a bonus weekend, at random across the year with no pattern the player can predict.
2. While a bonus weekend is live, every scored workout gets a 1.5 times XP multiplier, recorded on that workout so history never changes later.
3. Home shows the banner while the weekend is live, and only then.
4. The workout receipt and the workout screens show the 1.5 times beside the Energy line, so the reason for extra XP is visible.
5. No advance warning. The player may optionally get one "it's here" notification when a weekend starts, under the existing Bonus events switch, if Ollie wants it (see Open questions).

### The spec and node need updating first

`ironroad-app-spec.md`, "Bonus XP events" (line 275) still says "Random, roughly monthly, 1.5× on everything for 48 hours. Announced Friday via notification." The node `pr-bonus-events` in `docs/roadmap/tech-tree.json` has the same summary, "roughly monthly, announced Friday". Rewrite both, in this PR, to say random across the year, never on a cadence, not announced beforehand, per the 3 October ruling. (`docs/roadmap/` is edited through the roadmap tooling, not by hand; use `tools/roadmap/claim.py` for the node summary if it supports it, otherwise note the change for the controller.) `docs/product/2026-09-06-ironroad-pitch.md` (lines 238 and 396) and the grill-decisions document also mention weekends; leave the grill document as the historical record and add a dated note rather than rewriting it.

### Technical approach

**What exists to build on.**

- The one terminal multiplier on a workout's XP is the Energy multiplier. `SQLiteWorkoutOutcomeFinalizer` applies `terminalEnergy.multiplier.applying(to:)` to base XP and to the muscle-memory bonus (`Sources/IronroadPersistence/SQLiteWorkoutOutcomeFinalizer.swift:197-220`). The type is `RecoveryEnergyXPMultiplier`, an exact fraction (`Sources/IronroadCore/RecoveryEnergyXP.swift`), and the saved outcome per workout is `RecoveryEnergyXPOutcomePayload` (`:511-`), which already stores the multiplier, formula version, base XP and awarded XP, and is validated so that awarded equals base times the multiplier (`:558`). A weekend factor is another stored factor that must compose with this one in a defined order and be recorded the same way (a saved, versioned fact per workout), not recomputed from the clock when history is read. Inspect the finalizer end to end before choosing the shape; the product doc for personal records raises the same "order relative to P, Energy and muscle memory" question (`docs/product/2026-09-10-personal-record-xp-bonus.md`).
- Scoring is versioned, and a workout is replayed under the version stamped on it (`Sources/IronroadCore/ScoringVersion.swift`, `v7` current). A new factor that changes awarded XP means a new scoring version or a separately stamped, additive record, and workouts stamped earlier replay unchanged. Follow how `v7` (PR #291) was done.
- Seeded randomness exists for the visitors: `SeededStream`, `FNV1a64.hash(user.rawValue.utf8)` and `stream(seed:sourceRef:)` (`Sources/IronroadCore/RandomEvents.swift:1226-1247`). A bonus-weekend draw can use the same machinery.
- The reserved "Bonus events" notification preference exists (`bonusEvents`, `Sources/IronroadCore/WorkoutOutcome.swift:512-587`, stored by `SQLiteNotificationPreferenceStore`, toggled in `Apps/iOS/PhoneNotificationCoordinator.swift:417-431`). The visitor arrival push already uses it (plan `docs/superpowers/plans/2026-09-23-it-random-events-server.md`). A weekend-start push, if wanted, would share that switch. The content key `.bonusEvent` currently throws `unsupportedContentKey` on purpose (`Sources/IronroadCore/WorkoutOutcomeContent.swift:353`; reserved for this node by `docs/superpowers/plans/2026-09-08-decay-digest.md`).
- The grill workstreams planned this card as "G3" with tests named `MultiplierStackTests.worstCaseIs6_93` and `weekendCeilingIsEnforced` and a possible `bonus_weekend` table (`docs/superpowers/plans/2026-09-07-grill-workstreams.md`, card G3). Neither test exists on master; the comeback and neglect bonuses (`pr-comeback-neglect`, designed) that the 6.93 worst case depends on are also not built, so write the ceiling test against the multipliers that do exist and extend it when comeback ships.

**Proposed design** `[ASSUMPTION]` (confirm against the code before building):

1. Decide the schedule from a seeded draw per calendar year and weekend, so nothing is stored in advance and nobody, including the server operator, can see the next weekend by reading a table; the draw is a pure function of (player seed, ISO year and week), reproducible for audit and tests. Store only the fact that a workout was scored under a weekend, on the workout's outcome record. A player-by-player draw means different players get different weekends; a single draw for every player (a shared "everyone's bonus weekend") would be more social and cheaper to reason about. This is a genuine product choice (Open questions); the brief assumes one global draw per week, using a server-side secret salt so the schedule is not guessable.
2. A week is a bonus weekend with probability p, subject to the minimum gap decided by Ollie. "A handful of times a year" in the concept suggests about four to six weekends a year; the old spec said roughly monthly, about twelve. Do not guess: the count is an open question and must be a named constant, not inlined.
3. "Weekend" is Saturday 00:00 to Sunday 24:00 in the player's time zone (the concept: "Ends Sunday at midnight"), so the live window is 48 hours. Use the time zone the server already stores for the player (check how the XP forecast and the weekly digest resolve it, `Sources/IronroadServer/XPForecastService.swift`).
4. Add an optional `bonusWeekend` field to a read the Home already makes (the skills read or the Energy read; choose the one Home refreshes most often) giving `{ multiplier, endsAt }` while live, or nothing when not. The app shows the banner only from that field and never computes the schedule itself.
5. The receipt shows the factor beside the Energy line using the existing Energy block in the Log (`PhoneWorkoutXPContext`, `Apps/iOS/PhoneAdventureLogScreen.swift:829`, and `PhoneWorkoutEnergyCost`) and on the post-workout outcome screen (`Apps/iOS/PhoneWorkoutOutcomeScreen.swift`), reading the stored per-workout factor. A weekend workout viewed later still shows its 1.5 times.
6. The XP forecast (`Sources/IronroadServer/XPForecastService.swift`) scores planned sessions. It can include the multiplier only while a weekend is live (it cannot know future weekends, which is the point); decide and test what it does for a planned session whose date falls inside a live weekend.

**App side.** Add `PhoneBonusWeekendBanner` in `Apps/iOS/`, placed above the cards in the Home screen's stack (`Apps/iOS/PhoneHomeScreen.swift`, the card list around `:63`). Build it from existing art: find the gate steps, the blue pennant and bronze frame assets already in the app (the concept's image sources are in the canvas; `[ASSUMPTION]` they are the shipped Journey/gate and frame art; verify and list the exact asset names in the PR) and add only a slow shine, drawn the way the lamp reveal shimmer is (`Apps/iOS/RewardLightView.swift`). Fixed text sizes, house fonts, whole-number-style formatting for "1.5×". No Reduce Motion variant (removed from Ironroad). New art, if any is needed, goes through the art quality gate and is sent to Ollie as images.

## Out of scope

- Any fixed, monthly or Friday-announced schedule (rejected 3 October 2026).
- An advance countdown, a calendar of upcoming weekends, or any hint of the next date.
- The comeback and neglect bonuses (`pr-comeback-neglect`), lamps (`it-lamps`), and any multiplier other than the weekend.
- Changing the Energy multiplier or the decision that multipliers stack without a cap.
- Penalties or messages for missing a weekend.
- Watch UI beyond the receipt line `[ASSUMPTION]` (the concept shows the phone only).

## Depends on and blocks

- Depends on `pr-skills` (the node's only dependency; merged) and on the shipped Energy multiplier pipeline (`SQLiteWorkoutOutcomeFinalizer`), which the weekend factor composes with.
- Related, not blocking: `pr-comeback-neglect` (designed; lists `pr-bonus-events` as a dependency, so it waits for this node) and `it-random-events` visitors, which share the Bonus events notification preference and the seeded-draw machinery.
- Blocks `pr-comeback-neglect`, because that node's stacking tests assume the weekend multiplier exists.

## References

- Concept board: `ConceptBonusWeekend.dc.html` ("Any week: a bonus weekend, out of the blue"), https://claude.ai/artifact/A5914tKZUcovcV7TP3HPES.
- Spec: `ironroad-app-spec.md#bonus-xp-events` (line 259; the weekend line at 275 is out of date).
- Decisions: `docs/product/2026-09-06-grill-session-decisions.md` (decisions 1 and 2), `docs/product/2026-09-06-ironroad-pitch.md`, `docs/superpowers/plans/2026-09-07-grill-workstreams.md` (card G3), `HANDOVER.md` (the open item "bonus weekend x lamps", around line 2359).
- Register: `docs/product/2026-10-03-app-audit-register.json` (P5, R-P5).
- Code: `Sources/IronroadPersistence/SQLiteWorkoutOutcomeFinalizer.swift`, `Sources/IronroadCore/RecoveryEnergyXP.swift`, `ScoringVersion.swift`, `RandomEvents.swift` (seeded stream), `WorkoutOutcome.swift`, `WorkoutOutcomeContent.swift`; `Apps/iOS/PhoneHomeScreen.swift`, `PhoneAdventureLogScreen.swift`, `PhoneNotificationCoordinator.swift`, `RewardLightView.swift`.
- Captures: `design/reviews/2026-10-03-app-audit/before/13-home.jpg` (the Home the banner sits above).
- Reference branch (closed PR #286): nothing to port.

## Acceptance and proof

- With a weekend live, a scored workout's awarded XP is exactly the previous result times 1.5 (composed with Energy as designed), the stored per-workout record says so, and the receipt shows "1.5×" beside the Energy line. A workout scored outside a weekend is byte-identical to today.
- Home shows the banner only while the server says a weekend is live and removes it at the stated end; it never shows from a local clock guess.
- The draw is deterministic for a given seed and week, produces no weekend more often than the minimum gap allows, and over a simulated century of weeks averages the configured count a year (a statistical test with a fixed seed and a stated tolerance).
- A guard test that no code path creates a weekend from a monthly or fixed-weekday rule (for example, the draw has no input other than seed, year and week).
- A ceiling test: the weekend factor never exceeds 2, and stacked with the multipliers that exist, the composition is as decided (extend when comeback ships).
- Replay test: a workout scored under a weekend still shows 1.5 times after a full projection rebuild.
- After captures, in `design/reviews/2026-10-03-app-audit/after/bonus-weekend/`: Home with the banner (and a mid-shine frame), Home without it, the receipt with the 1.5× line. Review side by side with the concept frame, not the text of this brief.
- Release-log line (`Apps/Shared/releases.json`): "Surprise bonus weekends now boost every workout by half, with a banner on Home." (80 characters)

## Owner decisions, 15 October 2026

The owner approved the following rules in this chat; these questions are settled.

- Six weekends each year, shared by all players, at least four weeks apart.
- One start notification under the existing Bonus events preference; no advance announcement.
- Include all workout and cardio training XP. Exclude lamp XP.
- The weekend factor remains 1.5 times and composes multiplicatively with existing multipliers.
- Production activation remains off until separately authorised under the release workflow. Implementation and replay proof can progress now.

Earlier wording in this brief that refers to these as open questions is historical. The implementation note must make the shared time boundary and cross-year minimum-gap rule explicit, while keeping future dates out of player-facing reads.

## Checklist

- [ ] Claim node `pr-bonus-events`; update the node summary and `ironroad-app-spec.md` line 275 to the random, unannounced ruling.
- [ ] Read the finalizer and Energy outcome path end to end; write the design note (global or per-player draw, where the factor is stored, composition order, scoring version) in the PR description and get Ollie's answers to the open questions that change the design.
- [ ] Core: the seeded weekend draw as a pure function with named constants (count per year, minimum gap), with the statistical, gap and determinism tests.
- [ ] Server: stamp the factor on each scored workout under a new scoring version or additive record; expose the live weekend on a read Home already uses; keep earlier workouts replaying unchanged.
- [ ] App: `PhoneBonusWeekendBanner` on Home, built from existing art with a slow shine; receipt and outcome screen show the 1.5× beside the Energy line.
- [ ] Guard tests green; `./scripts/test.sh` passes.
- [ ] Take the after captures and save them under `design/reviews/2026-10-03-app-audit/after/bonus-weekend/`.
- [ ] Add the release-log line to `Apps/Shared/releases.json`.
- [ ] Ship in its own TestFlight build (`make update`); do not switch the weekend on in production without Ollie's word.
- [ ] Update the canvas artboard "Any week: a bonus weekend, out of the blue" and release roadmap node `pr-bonus-events` (`claim.py --release`).


## Implementation boundary — 15 October 2026

The implementation uses shared UTC Saturday 00:00–Monday 00:00 windows. A server-only SQLite state row persists cryptographic system entropy, and six constrained draws per calendar year are persisted with at least 28 days between starts, including the previous year's last start. Neither entropy nor future dates are exposed to players. The optional `/skills.bonusWeekend` field contains only the currently live window.

An additive, insert-once `bonus_weekend_source` row stores the original factor (1 or 1.5) and window per workout, derived award and activity. Existing sources migrate as neutral; sources before activation stay neutral. Pending activity records retain their own original stamp for a later Separate answer. Rebuilds read these records, never today's flag or clock. This avoids restamping historical scoring versions. The factor applies after P and muscle-memory grading and before Energy; generated pre-Energy set/award rows include it. Lamp grants are excluded. The original frozen-history path, activity receipts and workout outcome carry the same window.

Only a currently live window enters the XP forecast. Rescheduling or repeating beyond its end loses the factor; later bonus dates are never consulted. Pending-Energy forecast reconstruction retains the source's recorded factor.

Home uses the shipped `WorldClosedGate` artwork, the house fonts and bronze frame, a native blue pennant and a slow shine. A live banner expires at its server-provided end. `--ironroad-bonus-weekend-proof` is an isolated DEBUG fixture for the actual Home/receipt components; `--bonus-weekend-off` and `--bonus-weekend-receipt` select the other acceptance views.

A once-per-account/window notice uses the existing Bonus events preference and durable lease/retry/expiry outbox. No advance announcement is generated. Push-disabled and opted-out decisions are still recorded once, preventing later backlogs.

`IRONROAD_BONUS_WEEKENDS` defaults false and `fly.toml` explicitly sets false. No deployment, TestFlight upload or activation is part of this implementation. This supersedes the older checklist's TestFlight step. Per the repository's release-log rule, the activation PR adds the player-facing release note when the flag turns on.

Focused verification: fourteen tests across Core, persistence and server passed. After master integration, the host gate passed 4,087 tests across 478 suites and 106 focused integration tests passed. The generic iOS Simulator phone/embedded-Watch build passed. Four isolated native runtime captures were saved, hashed and viewed under the after/bonus-weekend review folder. Independent review remains the controlling task's separate gate before merge; production activation and physical-device acceptance are not claimed.
