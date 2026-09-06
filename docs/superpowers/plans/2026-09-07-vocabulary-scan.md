# The Speech Rule, Enforced — Implementation Plan (S4)

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. One Sonnet implementer in its own worktree; an Opus reviewer reads each task against this plan. Steps use checkbox (`- [ ]`) syntax. Nothing here touches `Apps/` except one test file in `Tests/IronroadAppOrchestrationTests`.

**Date:** 2026-09-07
**Punch card:** W2-S4 in `docs/superpowers/plans/2026-09-07-grill-workstreams.md`.
**Roadmap node:** `qa-vocabulary-scan`.
**Spec:** `docs/product/2026-09-06-grill-session-decisions.md`, decision 1 (the speech rule; the scan "retargeted from muscle groups and modalities to exercises, loads, reps and schedules"), decision 7 (the prologue is covered), the art brief §4 (the fight surface's own rule); the pivot plan's C15.
**Depends on:** nothing. Runs in parallel with S1.

**Goal:** One scan, `DisplayCopyPolicy`, refuses any display string that names a training action (an exercise, a load, a rep or set count, a frequency, a session) and allows skill names, muscle words, modality words and world requirements; it runs over every string table the server and the shared code hold, and every later surface (the prologue, corrections, the digest, the Watch's live copy) registers its strings with it. The fight registries keep their stricter style rule, renamed so nobody mistakes it for the speech rule.

## Global Constraints

- The scan is exact-token and phrase-based, like `FightCopyPolicy.violations` today; no stemming (the reverted attempt is recorded in that file's doc comment).
- A string that fails the scan fails the build: every enumeration test asserts an empty violation list.
- Skill display names are allowed by the speech rule; `EnglishWorkoutOutcomeContentV1`, clue-scroll conditions, gate copy and lock labels may carry them.
- The fight surface's style rule (no muscle or modality words in fight copy, skill names only on lock labels) stays as a second, narrower policy applied to the fight registries and `FightCopy` alone; it never widens to the app.
- UK English; every list is a named constant; tests never read the wall clock.

## What the code says today

- `FightCopyPolicy` (`Sources/IronroadCore/FightCopyPolicy.swift` L9–46) bans the fifteen skill raw values plus `muscle, cardio, lift, lifting, run, running, train, training, workout, session, set, rep, reps, gym, exercise, stretch, meditate, meditation, rest day` and the Hevy muscle-group words; `violations(in:)` lowercases, normalises apostrophes, splits on non-letters, matches whole tokens and phrases. `allDisplayStrings()` (L50–98) enumerates species, prayers, items and every `FightHand` card.
- Tests that scan today: `FightCopyPolicyTests` (`registriesAreClean` over `allDisplayStrings()`), `FightCopyTests.vocabulary` (`FightCopy.line` samples), `DerivedAwardsTests.titlesPassCopyPolicy`, `GatherTablesTests.namesPassTheBannedWordScan`, `ClueScrollsTests.conditionTextPassesBannedWordScan` (subtracting the named skill's display name).
- Strings the speech rule must cover and the old list would wrongly fail: `EnglishWorkoutOutcomeContentV1` (`WorkoutOutcomeContent.swift` L193–269: "Workout scored", "View workout"), `Skill.displayName`, strength-standard titles and `requirementText`, gather and fragment names, clue-scroll conditions, ingest reason strings in `WorkoutAdapter`, `HevyExerciseType` and `LiftingXP` L377 ("warm-up sets per exercise"), `SQLiteWorkoutHistoryStore` L192.
- No `.strings` or `.xcstrings` files exist; SwiftUI literals under `Apps/` are not enumerable and are out of scope for the enumeration (they are covered by review, and by G4's prologue registering its table).

## Decisions

1. **Two policies, two names.** `DisplayCopyPolicy` (new, the speech rule) and `FightSurfaceStyle` (the renamed `FightCopyPolicy`, the fight's stricter style). A type alias `FightCopyPolicy = FightSurfaceStyle` keeps every existing call site compiling for one release and is deleted in the last task.
2. **The banned list is training actions, in four named groups.** `DisplayCopyPolicy.Banned`: `exercises` (a curated list of exercise nouns and verbs, about sixty: `squat, squats, bench, deadlift, deadlifts, curl, curls, press, presses, pull-up, pull-ups, pullup, chin-up, dip, dips, row (only in the phrase "barbell row"/"cable row"/"dumbbell row"), lunge, lunges, plank, planks, burpee, burpees, crunch, crunches, sit-up, push-up, push-ups, pushup, shrug, shrugs, raise (in "lateral raise"/"leg raise"/"calf raise"), extension, extensions, fly, flyes, thruster, thrusters, clean, cleans, snatch, jerk, swing, swings (kettlebell), sprint, sprints, jog, jogging, treadmill, rower, erg`, plus every title in the Hevy template fixture at build time is **not** used, because production code must not depend on a fixture; the curated list is the rule and a test checks it against the fixture for coverage); `loads` (`kg, kgs, kilogram, kilograms, lb, lbs, pound, pounds, plate, plates, bodyweight`, and the pattern `\d+(\.\d+)? ?(kg|lb|lbs)`); `counts` (`rep, reps, set, sets, x\d+, \d+ ?x ?\d+`, the pattern `\d+ (reps?|sets?)`); `schedules` (`daily, weekly, every day, every week, per week, a week, times a week, twice a week, session, sessions, workout, workouts, gym, rest day, train, training, programme, program, routine, split`). Allowed by construction and asserted by test: every `Skill.displayName`, `muscle`, `cardio`, `lift`, `lifting`, `run`, `running`, `walk`, `swim`, `cycle`, `stretch`, `meditate`, the Hevy group words. `row` and `raise` and `press` are ambiguous English; the phrase forms are banned, the bare words allowed, and the test names the choice.
3. **Enumeration is a registry, not a grep.** `DisplayCopyRegistry` in `IronroadCore`: `static func register(context: String, strings: @escaping @Sendable () -> [String])` and `static func allDisplayStrings() -> [(context: String, text: String)]`. Core registers its own tables at first use (species, prayers, items, cards, outcome content, correction content once S1 lands, clue-scroll condition text with a sample of every template, gather tables, fragment sets, strength-standard titles and requirement texts, derived-award titles, ingest reason strings via a small `IngestCopy` enum that the adapter and `LiftingXP` read from instead of literals). The orchestration target registers `FightCopy.line` samples; G4 registers the prologue; N1 the digest; G8 the Watch live copy. One test in Core, `DisplayCopyPolicyTests.everyRegisteredStringPasses`, and one in each registering target.
4. **Ingest reason strings move to one enum.** `IngestCopy` (`Sources/HevyKit/IngestCopy.swift` or Core if HevyKit-free) holds the messages the adapter, `HevyExerciseType.resolveLoad` and `LiftingXP` emit ("warm-up sets per exercise" becomes "the first three warm-ups of each movement count at half"), so they are enumerable and pass the rule. The strings are user-facing in the workout detail.
5. **The world contract's W-COPY-01 narrows in prose only** (the pivot plan's Task 2); the Python generator's own scan, if any, is updated in G9 when the Swift port lands.

## File structure

- Create: `Sources/IronroadCore/DisplayCopyPolicy.swift`, `Sources/IronroadCore/DisplayCopyRegistry.swift`, `Sources/IronroadCore/IngestCopy.swift`, `Tests/IronroadCoreTests/DisplayCopyPolicyTests.swift`, `Tests/IronroadCoreTests/DisplayCopyRegistryTests.swift`.
- Modify: `Sources/IronroadCore/FightCopyPolicy.swift` (rename to `FightSurfaceStyle`; alias), `WorkoutOutcomeContent.swift`, `ClueScrolls.swift` (the stale "stems" comment at L313 goes), `StrengthStandards.swift`, `GatherTables.swift`, `FragmentSets.swift`, `DerivedAwards.swift` (register), `Sources/HevyKit/WorkoutAdapter.swift`, `HevyExerciseType.swift`, `Sources/IronroadCore/LiftingXP.swift` L377, `Sources/IronroadPersistence/SQLiteWorkoutHistoryStore.swift` L192, `Tests/IronroadAppOrchestrationTests/FightCopyTests.swift`, every test that calls `FightCopyPolicy` (rename), `docs/operations/qa-rig.md` (one line: the scan and how to run it).

---

### Task 1: `DisplayCopyPolicy` and its lists

- [ ] **Step 1: Failing tests.** `DisplayCopyPolicyTests`: `allowsSkillNamesAndRequirements` ("Haul · Back 60", "Flee · Endurance 30", "Chest is 58", "soft to blunt", "Steady-state effort" all pass); `refusesExercises` ("do some calf raises", "three sets of eight", "bench day", "go for a run" → **passes**; "run" is a modality; the test says so); `refusesLoads` ("add 5 kg", "two plates"); `refusesCounts` ("5x5", "12 reps", "3 sets"); `refusesSchedules` ("train legs twice a week", "your session", "rest day tomorrow"); `phraseFormsOnly` ("barbell row" fails, "a row of tiles" passes; "lateral raise" fails, "raise the banner" passes); `curatedListCoversTheFixture` (every non-custom title in `qa/fixtures/exercise-templates.json`, lowercased, contains at least one banned exercise token or is in a named allow-list of titles that are not exercises, e.g. "Other"; the test reads the fixture from `#filePath`, production does not); `wholeTokensNoStemming`; `listsAreNamedAndDisjoint`.
- [ ] **Step 2: Run; expect "cannot find 'DisplayCopyPolicy'".**
- [ ] **Step 3: Implement** with `violations(in:) -> [String]` on `FightCopyPolicy`'s tokeniser, factored into a shared `CopyTokeniser`.
- [ ] **Step 4: `./scripts/test.sh --filter DisplayCopyPolicyTests`; read the count. Commit** "DisplayCopyPolicy: training actions banned, skills and modalities allowed".

---

### Task 2: The registry and every Core table

- [ ] **Step 1: Failing tests.** `DisplayCopyRegistryTests.everyRegisteredStringPasses` (registers Core's tables, asserts zero violations, and asserts the registry holds at least the contexts `species, prayers, items, cards, outcomeContent, clueScrolls, gatherTables, fragmentSets, strengthStandards, derivedAwards, ingest`); `registryIsIdempotent`; `ingestCopyIsEnumerated` (every `IngestCopy` case appears). Run it: it must fail on today's strings that name a training action (find them; expect "warm-up sets per exercise" and any `session`/`workout` in outcome content such as "Workout scored", which is a session word by Decision 2 and must be reworded to "Scored" / "Checked" / "View the log" with the rewording named in the commit).
- [ ] **Step 2: Implement** the registry, the registrations, `IngestCopy`, and the rewordings. `EnglishWorkoutOutcomeContentV1` keeps its `contentVersion` (a rewording is not a new version by the outcomes design: "rewording does not require edits to XP rules"; the reviewer confirms no persisted presentation is re-rendered).
- [ ] **Step 3: Filter, full suite, count. Commit** "DisplayCopyRegistry: every Core string table registered and clean; ingest copy is an enum".

---

### Task 3: The fight's style rule, renamed; the orchestration target registers

- [ ] **Step 1: Failing tests.** Rename `FightCopyPolicyTests` to `FightSurfaceStyleTests` with the same assertions; add `lockLabelsAreExempt` ("PRAYER 35", "ENDURANCE 30" pass the style rule through a `lockLabel:` entry point); `FightCopyTests.registersWithTheDisplayCopyRegistry` (the orchestration target's `FightCopy.line` samples appear under context `fightCopy` and pass `DisplayCopyPolicy`).
- [ ] **Step 2: Implement** the rename with the alias, the lock-label exemption, the registration in `FightCopy` (a static `registerDisplayStrings()` the test calls; the app calls it at launch in G4).
- [ ] **Step 3: Filter, full suite, count. Commit** "FightSurfaceStyle: the fight's stricter rule, lock labels exempt".

---

### Task 4: Delete the alias; documents; release

- [ ] **Step 1:** Replace every `FightCopyPolicy` reference with `FightSurfaceStyle`; delete the alias; `grep -rn FightCopyPolicy Sources Tests Apps` is empty. Correct `ClueScrolls.swift` L313. `docs/operations/qa-rig.md` gains one line under the gates: `./scripts/test.sh --filter "DisplayCopyPolicyTests|DisplayCopyRegistryTests"`.
- [ ] **Step 2:** Full suite; count; release `qa-vocabulary-scan` to `branch`, then `merged` in the pull request.

## Acceptance criteria

- `DisplayCopyPolicyTests` at least 9; `DisplayCopyRegistryTests` at least 3; `FightSurfaceStyleTests` at least 4; each seen failing once.
- `grep -rn "FightCopyPolicy" Sources Tests Apps` is empty at the end.
- `grep -rn '"warm-up sets per exercise"\|"Workout scored"' Sources` is empty.
- `FightEngineTests.golden` unchanged (no registry string is part of the fight log).

## Rejected designs

- **One policy with a mode flag.** Two rules with different scopes and different owners; a flag invites the wrong one.
- **Stemming.** Reverted once already; "sets" would need "set", but "settings" would fail.
- **Banning `run`.** A modality word by decision 1; FLEE stays FLEE by Ollie's choice, not by the scan.
- **A build-time list from the Hevy fixture.** Production must not depend on a QA fixture; the curated list is the rule and the fixture only checks its coverage.
