# Workout-only IronRoad: first-slice contract

**Date:** 2026-09-08. **Status:** accepted direction, recorded from Ollie's request
to turn the assessment into a plan, save it to master and start subagent development.
**Assessment:** [live/code audit](../roadmap/2026-09-08-hevy-levels-mini-app.md).
**Delivery:** [campaign plan](../superpowers/plans/2026-09-08-workout-only-first-slice.md)
and [punch cards](../superpowers/plans/2026-09-08-workout-only-punch-cards.md).

## The useful release

Finish a workout in Hevy, earn XP on Fly while IronRoad is closed, then view
Stats and the congratulations on iPhone or Apple Watch. There
is a readable XP receipt even when no level is crossed. The existing server and
database remain authoritative; this progress is the full game's progress later.

**September 9 single-app correction:** the slice is a complete workout loop
inside the existing Ironroad app. The original three-tab Workouts shell and
Workouts/Journey preference were an implementation misinterpretation and are
withdrawn. Use the accepted top/bottom navigation, stone pillars, retained panels
and actual destinations. Skills shows earned levels; Home and Adventure Log
show the same saved workouts/results; Settings owns setup and body mass.
Existing game, gear and Energy access remains. One refresh coordinator, ledger,
outcome inbox and connection scope serve both this loop and future gameplay.
No temporary progress, separate app identity or second production database.
Read the [single-app work order](../superpowers/plans/2026-09-09-unified-phone-workout-loop.md).

**Latest September 9 Watch amendment:** configure only on iPhone and sync
automatically to Watch. The Watch then reads the server directly and retains
progress without a nearby phone. Its established slotted honeycomb exposes the
phone's seven non-game tabs plus Results and Energy; there is no Journey tab or
second launcher. A floating centre control prevents getting lost while panning.
Read the [parity work order](../superpowers/plans/2026-09-09-watch-phone-parity.md);
it supersedes earlier manual Watch setup and optional-transfer instructions.

## Scoped amendments

This document takes precedence only for this workout-only slice:

1. **Energy does not delay these new workouts.** The release selects an immediate
   neutral policy: Energy multiplier 1/1, no required sleep/HealthKit/phone evidence.
   The server finalises through its atomic score/outcome path. The policy is stored
   per workout. Existing pending workouts keep their existing evidence/deadline
   policy, and terminal outcomes retain their recorded multiplier and presentation.
   Enabling Energy later affects new workouts only. The standard evidence policy
   remains the server's compatibility default until the release configuration is
   deliberately changed. This amends the latency requirement in the September 2
   Energy/outcome designs; it does not fabricate a phone attestation.
2. **A workout release precedes the full game.** The September 6 decision 15
   no longer requires prayer or cardio before this slice. The September 9
   notification amendment below adds Watch and push acceptance to the requested
   experience while retaining an independently useful phone loop.
   Reviewed S1/S2 lifting versioning, chronological corrections, the approved
   lifting formula and body-mass handling remain release requirements. App-side
   reliability and immediate finalisation may be built against master before
   those prerequisites merge; this does not authorise an incomplete v2 deployment.
3. **One backfilled workout, then ongoing recovery.** Preserve decision 7's newest
   workout within fourteen days, exactly once. Persist the connection boundary
   and completed bootstrap state; subsequent missed-delivery recovery covers the
   period from connection onwards. Prologue/game instruction is deferred. Import
   all later missing workouts through the same durable scoring/replay boundary,
   including an older delivery arriving after a newer workout.
4. **Notifications are a transport.** Permission denial does not stop XP or the
   in-app celebration. On September 9 Ollie required the OSRS treatment on Watch,
   phone notification banners/inbox and push notifications, with art sized for
   each channel. The [channel work order](../superpowers/plans/2026-09-09-level-up-notification-channels.md)
   defines native Watch/phone layouts, iOS thumbnail and expanded notification
   extensions, actual delivery proof and truthful text fallback. Widgets and live
   workout tracking remain later work. Apple's collapsed system frame and paired
   device routing remain platform behavior.
5. **Watch owns its experience; iPhone owns configuration.** The automatically
   delivered connection persists through relaunch. iPhone saves, changes and
   clears are authoritative when delivered. Native launch/resume/refresh recovers results without push,
   caches current reads for offline use and durably retries rendered-result
   acknowledgements. Scope changes retire old data and network work immediately.
   Only the server URL, read key and optional notification-write key are needed
   on Watch; app-write and Hevy credentials remain outside this path.

The final lifting formula remains `reps × 250 × I^2.5 × P × S`, with
`P = 1 + 9(L/99)^2`, the approved strength term and dated body-mass inputs.
The first implementation wave changes no XP formula or scoring-version ID.
Once a version has scored production data, its meaning is immutable. Formula
tuning affects later versions; a deliberate historical rescore is named and
announced. No reset of earned progress is part of this programme.

## Observable behaviour

- [ ] Fifteen skills use `Skill.allCases` and `LevelCurve`; the eleven lifting
  skills can earn XP here. The four HealthKit skills are visible but not falsely
  advertised as connected sources.
- [ ] A new connection with no eligible workout shows all skills at level 1,
  total 15 and truthful empty history. Connection success does not imply a
  workout has arrived or been processed.
- [ ] A supported workout produces a terminal result without a phone request.
  Duplicate webhook, bootstrap and catch-up paths cannot award it twice.
- [ ] Stats and the outcome use the same effective progression rules, including
  decay and muscle memory. An old receipt reports the level at its transaction;
  later workouts may legitimately make the current grid higher or lower.
- [ ] Level-up copy is factual and shared through the versioned content catalogue.
  Example: “Congratulations! Your Chest level is now 12.” Each raised skill has
  its own message at its final recorded level; a jump from 1 to 30 gives one
  level-30 message. Several skills share one logical workout receipt while their
  notifications remain distinct. No level crossed means an ordinary XP receipt.
- [ ] Multiple arrivals queue; push plus polling of one event does not produce
  two celebrations. Explicitly reopening a historical notification is permitted.
- [ ] Canonical content is marked seen only after rendering. Failed receipts
  retry after the view disappears and after relaunch, without another XP write.
  Exactly-once pixels across a crash before acknowledgement are not promised.
- [ ] Launch, resume and an active refresh loop discover results without push.
  The proposed foreground cadence is 15 seconds, with bounded 30/60-second
  failure backoff. Backgrounding cancels work; resume/retry bypasses backoff.
- [ ] Cached Stats survive disconnection, displaying last successful update and
  a factual error. A previous connection's response or cached history cannot
  appear after switching connection identity.
- [ ] Unsupported/custom/timed movements remain visible with an explanation and
  no invented XP. Timed planks currently score no lifting XP. No new duration
  formula is included merely to make every tile move.
- [ ] Reduce Motion shows final facts promptly; VoiceOver reads skill, XP and
  level transition. The static parchment is immediately available and Continue or
  Skip reveals all facts without a timer. Existing Map/game navigation continues to work.
- [ ] Watch, phone banner/inbox and native notifications show correctly scaled
  skill art and readable level-up messages. Native preview rendering creates no
  canonical receipt; opening it fetches the recorded result through the existing route.
- [ ] Notification cards contain only the skill art and congratulations, with
  native opening/dismissal and no custom Continue/Skip/page footer. The phone's
  full result retains its own navigation to complete workout facts.
- [ ] Watch setup, Stats/history/results, source status and recovery work without
  iPhone. Locally owned settings survive newer companion messages and clears;
  choosing to follow iPhone settings is explicit and optional.

## Data/action invariants

| Action/state | Required invariant | Proof owner |
|---|---|---|
| New immediate-policy score | Award, history, policy, neutral terminal outcome, canonical copy and receipt commit consistently; every failpoint rolls back | W1 integration tests |
| Existing evidence-policy pending row | Same challenge, deadline and original policy after deploy/configuration flip | W1 migration/configuration tests |
| Duplicate import or correction revision | One original award per source ID; one correction per source revision; stable retry identity | W5/W6 integration |
| Changed Hevy weight or deleted workout | Chronological replay uses stamped formulas and load inputs; corrects bests, XP and levels without replaying played world state | S1-R and S1 completion |
| Same event from list and push | One queue entry; active detail/banner is not overwritten | W2 inbox tests |
| Seen request fails or write key rotates | Pending receipt stays scoped to endpoint/read identity and retries with current write credentials | W2 persistence tests |
| Watch-owned connection receives phone configuration | Active credentials, visible scope and cached data stay unchanged; explicit follow is atomic and respects latest companion freshness | Watch ownership and recovery tests |
| Server/APNs unavailable | No lost XP, fabricated result or cleared last-known Stats; outbox/ingest retry independently | W1/W2/W7 |
| Source formula version changes | Prior workout retains its historical version and Energy policy | S1/S2 release gates |

The earning trigger is a completed real workout; there is no “claim XP” button.
The app reads server facts and acknowledges display. It never writes to Hevy.
The Hevy key remains on the server and existing scoped app credentials remain in
Keychain. No deployment, secret rotation, production reset or workout replay is
performed by merging this planning document.

## What counts as released

One real Hevy workout, completed while IronRoad is closed, is linked by source ID
to exactly one server award/outcome and the phone's new Stats/reveal. Repeating
its delivery changes no XP. The same build recovers an unseen result with push
denied, preserves Stats while offline and handles a delayed import/correction in
the isolated QA rig. Record actual server/app commits, image/schema/scoring/policy
versions and physical-phone evidence. Until then this is built work, not a live loop.

The September 9 notification amendment additionally requires physical Watch and
APNs proof after token/topic/environment setup. Track that evidence independently
from the phone loop so a local preview cannot imply live push delivery. The Watch
amendment also requires native setup, reads, offline progress and result recovery
without a running phone. Full-game roadmap gates remain separate.
