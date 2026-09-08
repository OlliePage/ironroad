# Workout-only IronRoad: first-slice contract

**Date:** 2026-09-08. **Status:** accepted direction, recorded from Ollie's request
to turn the assessment into a plan, save it to master and start subagent development.
**Assessment:** [live/code audit](../roadmap/2026-09-08-hevy-levels-mini-app.md).
**Delivery:** [campaign plan](../superpowers/plans/2026-09-08-workout-only-first-slice.md)
and [punch cards](../superpowers/plans/2026-09-08-workout-only-punch-cards.md).

## The useful release

Finish a workout in Hevy, earn XP on Fly while the phone is closed, then open
IronRoad into Stats and see the new levels and a congratulations message. There
is a readable XP receipt even when no level is crossed. The existing server and
database remain authoritative; this progress is the full game's progress later.

The phone has three destinations: **Stats**, **Workouts**, **Settings**. The
workout view uses existing icons, fonts and outcome treatment. It does not
construct a map, character renderer, fight, equipment coordinator or loot screen.
The same iPhone target retains the game view. A persisted Settings choice switches
between Workouts and Journey; Workouts is the default when no choice exists.
Existing game/demo UI tests select Journey explicitly. No new app identity,
second production database, account system or raw Health upload is introduced.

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
2. **A phone-first release precedes the full game.** The September 6 decision 15
   no longer requires prayer, cardio or physical Watch proof before this slice.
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
   in-app celebration. Lock-screen APNs setup/proof follows the useful phone loop.
   A Watch installation, widgets and live workout tracking are later cards.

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
  Example: “Congratulations! Your Chest level is now 12.” Several skills and
  levels share one logical result. No level crossed means an ordinary XP receipt.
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
  level transition. Existing Journey navigation continues to work.

## Data/action invariants

| Action/state | Required invariant | Proof owner |
|---|---|---|
| New immediate-policy score | Award, history, policy, neutral terminal outcome, canonical copy and receipt commit consistently; every failpoint rolls back | W1 integration tests |
| Existing evidence-policy pending row | Same challenge, deadline and original policy after deploy/configuration flip | W1 migration/configuration tests |
| Duplicate import or correction revision | One original award per source ID; one correction per source revision; stable retry identity | W5/W6 integration |
| Changed Hevy weight or deleted workout | Chronological replay uses stamped formulas and load inputs; corrects bests, XP and levels without replaying played world state | S1-R and S1 completion |
| Same event from list and push | One queue entry; active detail/banner is not overwritten | W2 inbox tests |
| Seen request fails or write key rotates | Pending receipt stays scoped to endpoint/read identity and retries with current write credentials | W2 persistence tests |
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

APNs has a separate physical-device proof after token/topic/environment setup.
The existing phone-and-Watch, full progression and full-game roadmap gates are
not satisfied by this narrower phone release.
