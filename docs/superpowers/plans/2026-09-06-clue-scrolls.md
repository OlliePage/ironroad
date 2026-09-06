# Clue Scrolls — Implementation Plan

> **For agentic workers:** one implementer builds this on the current branch, proved by
> `./scripts/test.sh` inside the running Swift 6.2.4 container. A second, independent reviewer
> reads the result adversarially before it is committed. Steps use checkbox syntax; tick them in
> the commit that completes them. Nothing here touches `Apps/`.

**Date:** 2026-09-06
**Roadmap node:** `it-quests` (claimed on `claude/fight-screen-xcode-gates-b45tnt`).
**Spec:** `ironroad-app-spec.md`, *What drops*: "**Clue scroll** (uncommon). A generated
micro-challenge with a 7-day expiry — 'three sets above 85 % on any horizontal push', 'a hike
with 400 m of ascent', 'a session touching four muscle groups you haven't trained this month'.
Reward is cosmetic. This is the quest system, but earned rather than prescribed, so the app never
nags." *Freedom to combine*: "Clue scrolls keep their expiry, since they're a challenge rather
than a resource." *Quests tab*: "Where clue scrolls live, so they never occupy a bag slot. Each
shows its condition, days remaining, and partial progress where the condition is countable …
Completion is detected automatically from a qualifying workout and pushes like a level-up; the
reward arrives as a casket you open, consistent with drops. Expired scrolls perish and are shown
as perished rather than disappearing." Depends on `it-drop-table` (merged) and `nt-outcomes`
(merged).
**Architect:** this document is the design. Decisions Ollie may want to overturn are marked
**Assumption** and must be repeated in the commit message.

## Goal

A scored session may drop a clue scroll: a generated challenge with a seven-day expiry, judged
automatically from later workouts' immutable traces inside the score commit, rewarded through the
session-drop bundle of the workout that completes it, and shown on `GET /quests` with countable
progress, completed and perished. Scrolls never occupy a bag slot. Nothing here pushes: the
outcome copy is versioned and immutable, so "pushes like a level-up" is a later content version
(**Decision 8**).

## Decisions

1. **One more unit roll, after the session table.** `ScoringWorkoutProcessor` draws one unit
   roll after the `SessionDropTable.default.entries.count + 1` session rolls; `ClueScrollRules
   .chance(baseWorkoutXP:)` is `min(maximumChance, baseWorkoutXP / baseXPPerUnitChance)` with
   `maximumChance` **0.10** and `baseXPPerUnitChance` **12,500** (uncommon; the same cap point of
   1,250 XP as every other entry — **Assumption**). A win while the user already holds
   `ClueScrollRules.maximumActiveScrolls` (**3**, **Assumption**) unexpired, uncompleted scrolls
   is skipped and logged, so scrolls never pile up unread. Equipment cannot improve the odds: the
   figure is unmodified base XP, as for every other roll (pin it as the drop table did).
2. **Generation is deterministic from the workout.** `ClueScrollGenerator.generate(seed:
   history:rules:)` draws from `SeededStream(seed: FNV1a64.hash(user.rawValue.utf8), name:
   "clue:<workoutID>")` so a retried ingest generates the same scroll (and `UNIQUE (user_id,
   source, source_ref)` makes a second write a no-op anyway). Templates are a registry,
   `ClueScrollTemplates.all`, each with a named parameter range and an eligibility rule over the
   user's recent history (`ClueScrollHistory`: lifting skills trained in the last
   `historyDays` **90** days with the best single-session scored-set count and best
   single-session volume per skill, the set of skills trained in the last `untrainedDays`
   **30** days, and session count in the window). A template with no eligible parameters is
   skipped; if none is eligible, no scroll is issued. All four templates are judgeable from
   `workout_set`, `workout_set_xp` and `workout_log` alone — the spec's hike example needs
   HealthKit and is out of scope until cardio XP exists (say so in HANDOVER):

   | Template id | Condition text (UK English, never names a skill outside its display name) | Parameters | Countable progress |
   |---|---|---|---|
   | `sets_on_skill` | "Log {n} scored sets for {skill} in one session" | `n` drawn from `setsRange` **8…15**; skill from the eligible lifting skills | best session's count so far, of `n` |
   | `untrained_skills` | "One session touching {k} skills you have not trained in the last 30 days" | `k` from `untrainedRange` **2…4**, capped at the number of untrained lifting skills | best session's count so far, of `k` |
   | `volume_on_skill` | "Lift {v} kg for {skill} in one session" | `v` = `volumeTargetMultiplier` **1.10** × the skill's best session volume in the window, rounded up to `volumeRounding` **50** kg; ineligible without history | best session volume so far, of `v` |
   | `sessions_in_window` | "Log {n} sessions before this scroll perishes" | `n` from `sessionsRange` **3…4** | sessions since issue, of `n` |

   Every range and multiplier is a `ClueScrollRules` field (**Assumption**, all of them).
   "Scored set" is `workout_set.is_scored = 1`; a set's skill is every `workout_set_xp.skill`
   row it has; volume is `weight_kg × repetitions` over scored sets attributed to the skill
   (a set attributed to two skills counts fully for each, as XP attribution already does).
   Skill display names come from the same source the skills payload uses; check
   `FightCopyPolicyTests` accepts every condition string (add them to the scan if the scan
   covers content registries).
3. **Judged in the score commit, from the trace, after the drops.** `SQLiteWorkoutScoreStore
   .commit` gains a step after `writeSessionDrops`: load the user's active scrolls (issued,
   not completed, `expires_at > occurredAt`), evaluate each against this workout (and, for
   `sessions_in_window`, the count of `xp_award` rows with `occurred_at` in
   `[issued_at, expires_at]`), and for each satisfied scroll stamp `completed_at =
   occurredAt`, `completed_workout_id = workoutID`, and write the reward. A scroll is active
   iff `expires_at > now`, the same comparator the cap check and `GET /quests`' active list
   use; a workout completes an active scroll iff `occurred_at < expires_at` — **open at the
   end**, not closed (fixer pass L1 revises the original closed-interval **Assumption** below:
   a workout landing exactly at `expires_at` now never completes the scroll, matching every
   other site's own treatment of that same boundary). A scroll issued by this very workout is
   not judged by it.
4. **The reward is cosmetic and arrives through the drops bundle.** `ClueScrollRules
   .rewardFragments` (**2**, **Assumption**) fragments of a set chosen by the scroll's own
   stream, written to `session_drop` for the completing workout — the bundle the user opens
   from the workout row is the spec's casket. Because `session_drop` is `UNIQUE (user_id,
   workout_id, item_id)`, write with `ON CONFLICT … DO UPDATE SET quantity = quantity +
   excluded.quantity`, and pin that a workout which also rolled the same fragment ends with
   the summed quantity. `roll` and `chance` on a reward row are **1.0** and **1.0** (a
   guaranteed drop); document that in the migration comment.
5. **Persistence, migration `v21-clue-scroll`** (the node-behaviours plan takes v20): `clue_scroll
   (id INTEGER PRIMARY KEY, user_id, source TEXT CHECK (source IN ('session','event')),
   source_ref TEXT, template TEXT, params_json TEXT, condition_text TEXT, skill TEXT NULL,
   target INTEGER, issued_at DOUBLE, expires_at DOUBLE, completed_at DOUBLE NULL,
   completed_workout_id TEXT NULL, reward_json TEXT, UNIQUE (user_id, source, source_ref))`,
   index `(user_id, expires_at)`. `source = 'session'` with `source_ref = workout_id` for a
   drop; `source = 'event'` with `source_ref = <region>:<leg>` for the event node (Decision 7).
   Rows are never deleted; expiry is a projection (`perished` = not completed and
   `expires_at <= now`).
6. **`GET /quests` (read key).** `QuestsPayload {active: [ClueScrollPayload], completed:
   [ClueScrollPayload], perished: [ClueScrollPayload]}`; each `{id, template, conditionText,
   skill?, target, progress, issuedAt, expiresAt, daysRemaining, completedAt?,
   completedWorkoutID?, reward: [{itemID, quantity}]}`. `progress` is computed live from the
   trace per Decision 2's last column (best session in `[issued_at, min(now, expires_at)]`).
   `daysRemaining` is `ceil((expires_at − now) / secondsPerDay)`, never negative. Completed
   and perished lists are bounded by `ClueScrollConstants.maximumListed` (**50**), newest
   first. `503` when the store is nil, `401`.
7. **A seam for the event node.** `SQLiteClueScrollStore.grant(db: Database, user: UserID,
   at: Date, source: ClueScrollSource, sourceRef: String) throws -> ClueScrollRecord?` issues a
   scroll inside a caller's transaction (used by `wd-nodes`, built in parallel, through a
   closure it is handed at composition; do not import or reference that plan's types). It
   applies the same `maximumActiveScrolls` cap and returns nil when capped or when no
   template is eligible.
8. **No push in this plan.** Level-ups reach the phone through the versioned, immutable
   workout outcome; adding a "scroll completed" line means a new content version and a
   presentation change on the phone. State in HANDOVER that the Quests tab reads
   `GET /quests` and that the push is owed to the outcome content's next version.

## Tasks

### Task 1 — Core: rules, templates, generator, judge, payloads
- [x] `Sources/IronroadCore/ClueScrolls.swift`: `ClueScrollRules` (+`.default`, `validate()`),
      `ClueScrollConstants`, `ClueScrollSource`, `ClueScrollTemplate` (id, `conditionText(params:)`,
      `eligible(history:rules:)`, `draw(stream:history:rules:) -> ClueScrollParameters?`),
      `ClueScrollTemplates.all` in the table's order, `ClueScrollHistory`, `ClueScrollGenerator
      .generate(...)`, `ClueScrollJudge.evaluate(scroll:session:sessionsInWindow:) -> Int` (progress
      for one session; completion is `progress >= target`), `ClueScrollSession` (the per-session
      facts: scored-set count per skill, volume per skill, skills touched), `chance(baseWorkoutXP:)`.
- [x] `ClueScrollPayloads.swift`: `ClueScrollPayload`, `QuestsPayload`.
- [x] Tests (`ClueScrollsTests`): determinism (same seed, same scroll); every template's eligibility
      and parameter bounds; `untrained_skills` capped at the available count; `volume_on_skill`
      rounding; the judge on hand-built sessions for all four; chance shape; `validate()`; condition
      strings pass the banned-word scan.

### Task 2 — Persistence
- [x] Migration `v21-clue-scroll`; pin in `MigrationLedgerTests`/`DatabaseTests`; runbook ledger.
- [x] `SQLiteClueScrollStore: ClueScrollStore` (protocol in `IronroadServer/ClueScrollStores.swift`,
      the `FightStores.swift` precedent): `quests(at:for:)`, and the internal `issue(db:…)`,
      `judge(db:workoutID:occurredAt:user:)`, `history(db:at:user:)` used by the commit path, plus
      `grant(...)` per Decision 7. `SQLiteWorkoutScoreStore.commit` gains `clueScrollRoll: Double?`
      (nil when the processor drew none — the two-argument overloads pass nil) and calls issue/judge
      per Decisions 1–4 after `writeSessionDrops`.
- [x] Tests (`SQLiteClueScrollTests`): issue on a winning roll and not on a losing one; the cap;
      retry writes one row; judge completes and writes the reward with the summed-quantity conflict
      case; a scroll is not judged by its own workout; expiry boundary; perished projection;
      progress for each template; other user invisible; `grant` inside a caller transaction.

### Task 3 — Server: processor, route, docs
- [x] `ScoringWorkoutProcessor` draws the extra roll and passes it; update every scripted-roll test
      (`ScoringWorkoutProcessorTests` currently scripts 11 rolls per pass) and the integration test.
- [x] `GET /quests` per Decision 6; `QuestRouteTests`. Wire `clueScrolls:` optionally in
      `WebhookRouter.build`, `ServerStores`, `SQLiteStoreSet`, `ServerComposition`.
- [x] README route paragraph; HANDOVER *Items* paragraph ("Clue scrolls") with every assumption,
      Decision 8, and the HealthKit-conditions note.

## Verification

`./scripts/test.sh -j 3` green; `FightEngineTests.golden` unmoved; ledger pinned through v21.
